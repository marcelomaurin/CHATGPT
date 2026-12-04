unit aivoicerecognizer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  {$IFDEF MSWINDOWS}
  ComObj, ActiveX, Variants,
  {$ENDIF}
  aibase, LResources,
  fphttpclient, opensslsockets, fpjson, jsonparser;

type
  TAIVoiceRecognitionEngine = (vreOpenAIWhisper, vreSAPI, vreSystemDefault, vreChromeWebSpeech);

  TAIVoiceRecognizedEvent = procedure(
    Sender: TObject;
    const AText: string
  ) of object;

  { TAIVoiceRecognizer }

  TAIVoiceRecognizer = class(TAIBaseComponent)
  private
    FAudioFile     : string;
    FLanguage      : string;
    FPromptText    : string;
    FEngine        : TAIVoiceRecognitionEngine;
    FChatGPTToken  : string;
    FOpenAIToken   : string;
    FOpenAIModel   : string;
    FOpenAIEndpoint: string;
    FRecognizedText: string;
    FOnRecognized  : TAIVoiceRecognizedEvent;

    function TranscribeOpenAIWhisper(const AFileName: string; out AText: string): Boolean;
    function TranscribeSAPI(const AFileName: string; out AText: string): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure Clear;
    function Recognize(const AAudioFile: string = ''): Boolean;
    function TranscribeFile(const AFileName: string; out AText: string): Boolean;

  published
    property AudioFile: string read FAudioFile write FAudioFile;
    property Language: string read FLanguage write FLanguage;
    property PromptText: string read FPromptText write FPromptText;
    property Engine: TAIVoiceRecognitionEngine read FEngine write FEngine default vreOpenAIWhisper;
    property ChatGPTToken: string read FChatGPTToken write FChatGPTToken stored False;
    property OpenAIToken: string read FOpenAIToken write FOpenAIToken stored False;
    property OpenAIModel: string read FOpenAIModel write FOpenAIModel;
    property OpenAIEndpoint: string read FOpenAIEndpoint write FOpenAIEndpoint;
    property RecognizedText: string read FRecognizedText;

    property OnRecognized: TAIVoiceRecognizedEvent read FOnRecognized write FOnRecognized;
  end;

  // Alias para retrocompatibilidade com TAISpeechRecognizer
  TAISpeechRecognizer = TAIVoiceRecognizer;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AI Voice', [TAIVoiceRecognizer]);
end;

{ TAIVoiceRecognizer }

constructor TAIVoiceRecognizer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCategory := ccInput;
  FAudioFile := '';
  FLanguage := 'pt';
  FPromptText := '';
  FEngine := vreOpenAIWhisper;
  FOpenAIToken := '';
  FChatGPTToken := '';
  FOpenAIModel := 'gpt-transcribe';
  FOpenAIEndpoint := 'https://api.openai.com/v1/audio/transcriptions';
  FRecognizedText := '';
  FPrompt := 'TAIVoiceRecognizer realiza reconhecimento de voz e transcrição de áudio via Whisper e SAPI.';
  ClearError;
end;

destructor TAIVoiceRecognizer.Destroy;
begin
  inherited Destroy;
end;

procedure TAIVoiceRecognizer.Clear;
begin
  ClearError;
  FRecognizedText := '';
  FLastResult := '';
end;

function TAIVoiceRecognizer.TranscribeOpenAIWhisper(const AFileName: string; out AText: string): Boolean;
const
  CRLF = #13#10;
var
  Client: TFPHTTPClient;
  Boundary, BodyHeader, BodyFooter, ModelName: string;
  RequestStream: TMemoryStream;
  AudioData: TFileStream;
  ResponseText, Token: string;
  JSONData: TJSONData;
  Obj: TJSONObject;
begin
  Result := False;
  AText := '';

  Token := Trim(FOpenAIToken);
  if Token = '' then Token := Trim(FChatGPTToken);
  if Token = '' then
    Token := GetEnvironmentVariable('OPENAI_API_KEY');

  if Token = '' then
  begin
    SetError('OpenAI API Token nao configurado.');
    Exit(False);
  end;

  if not FileExists(AFileName) then
  begin
    SetError('Arquivo de audio nao encontrado: ' + AFileName);
    Exit(False);
  end;

  ModelName := Trim(FOpenAIModel);
  if ModelName = '' then ModelName := 'gpt-transcribe';
  Boundary := '---------------------------' + FormatDateTime('hhnnsszzz', Now);
  RequestStream := TMemoryStream.Create;
  AudioData := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  Client := TFPHTTPClient.Create(nil);
  try
    try
      // Field: model
      BodyHeader := '--' + Boundary + CRLF +
        'Content-Disposition: form-data; name="model"' + CRLF + CRLF +
        ModelName + CRLF;

      // Field: language (opcional)
      if Trim(FLanguage) <> '' then
        BodyHeader := BodyHeader + '--' + Boundary + CRLF +
          'Content-Disposition: form-data; name="language"' + CRLF + CRLF +
          Copy(FLanguage,1,2) + CRLF;

      // Field: prompt (opcional)
      if Trim(FPromptText) <> '' then
        BodyHeader := BodyHeader + '--' + Boundary + CRLF +
          'Content-Disposition: form-data; name="prompt"' + CRLF + CRLF +
          FPromptText + CRLF;

      // Field: file
      BodyHeader := BodyHeader + '--' + Boundary + CRLF +
        'Content-Disposition: form-data; name="file"; filename="' + ExtractFileName(AFileName) + '"' + CRLF +
        'Content-Type: application/octet-stream' + CRLF + CRLF;

      RequestStream.WriteBuffer(BodyHeader[1], Length(BodyHeader));
      RequestStream.CopyFrom(AudioData, AudioData.Size);

      BodyFooter := CRLF + '--' + Boundary + '--' + CRLF;
      RequestStream.WriteBuffer(BodyFooter[1], Length(BodyFooter));
      RequestStream.Position := 0;

      Client.ConnectTimeout := 10000;
      Client.IOTimeout := 20000;
      Client.AddHeader('Authorization', 'Bearer ' + Token);
      Client.AddHeader('Content-Type', 'multipart/form-data; boundary=' + Boundary);
      Client.RequestBody := RequestStream;

      ResponseText := Client.Post(FOpenAIEndpoint);
      if Client.ResponseStatusCode <> 200 then
      begin
        SetError('Falha na transcricao OpenAI: HTTP ' + IntToStr(Client.ResponseStatusCode));
        Exit(False);
      end;

      if ResponseText <> '' then
      begin
        JSONData := GetJSON(ResponseText);
        try
          if JSONData is TJSONObject then
          begin
            Obj := TJSONObject(JSONData);
            if Obj.IndexOfName('text') >= 0 then
            begin
              AText := Trim(Obj.Get('text', ''));
              Result := AText <> '';
              if not Result then SetError('Nenhuma fala reconhecida.');
            end;
            if Obj.IndexOfName('error') >= 0 then
            begin
              SetError(Obj.FormatJSON);
              Exit(False);
            end;
          end;
        finally
          JSONData.Free;
        end;
      end;
      if not Result and (LastError='') then SetError('Resposta de transcricao invalida.');
    except
      on E: Exception do
      begin
        SetError('Erro ao transcrever audio via OpenAI Whisper: ' + E.Message);
        Result := False;
      end;
    end;
  finally
    Client.Free;
    AudioData.Free;
    RequestStream.Free;
  end;
end;

function TAIVoiceRecognizer.TranscribeSAPI(const AFileName: string; out AText: string): Boolean;
begin
  Result := False;
  AText := '';
  {$IFDEF MSWINDOWS}
  try
    if AFileName = '' then ;
    SetError('SAPI Speech Recognition requer arquivo WAV gravado no formato SAPI.');
    Result := False;
  except
    on E: Exception do
      SetError('Erro no SAPI: ' + E.Message);
  end;
  {$ELSE}
  if AFileName = '' then ;
  SetError('SAPI esta disponivel apenas no Windows.');
  {$ENDIF}
end;

function TAIVoiceRecognizer.TranscribeFile(const AFileName: string; out AText: string): Boolean;
begin
  ClearError;
  Result := False;
  AText := '';

  case FEngine of
    vreOpenAIWhisper, vreSystemDefault:
      Result := TranscribeOpenAIWhisper(AFileName, AText);
    vreSAPI:
      Result := TranscribeSAPI(AFileName, AText);
    vreChromeWebSpeech:
      SetError('Chrome captura o microfone no navegador. Use TAIChromeSpeech; TranscribeFile nao e suportado.');
  end;
end;

function TAIVoiceRecognizer.Recognize(const AAudioFile: string): Boolean;
var
  TargetFile: string;
begin
  ClearError;
  Result := False;
  FRecognizedText := '';

  if Trim(AAudioFile) <> '' then
    TargetFile := AAudioFile
  else
    TargetFile := FAudioFile;

  if Trim(TargetFile) = '' then
  begin
    SetError('Nenhum arquivo de audio especificado para reconhecimento.');
    Exit(False);
  end;

  Result := TranscribeFile(TargetFile, FRecognizedText);
  if Result then
  begin
    FLastResult := FRecognizedText;
    FLastSuccess := True;
    Log(llInfo, 'Voz reconhecida com sucesso.');
    if Assigned(FOnRecognized) then
      FOnRecognized(Self, FRecognizedText);
  end;
end;

initialization
  {$I aivoicerecognizer_icon.lrs}

end.
