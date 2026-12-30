unit aidatasetgenerator;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Math, fpjson, jsonparser, LazUTF8, NeuralNetwork, LResources;

type
  TDatasetItem = class
  private
    FInput: string;
    FOutput: string;
  public
    constructor Create(const AInput, AOutput: string);
    property Input: string read FInput write FInput;
    property Output: string read FOutput write FOutput;
  end;

  { TAIDatasetGenerator }

  TAIDatasetGenerator = class(TComponent)
  private
    FItems: TList;
    FBlockedPrefixes: TStringList;
    FValidationSplitMod: Integer;
    FValidationSplitRemainder: Integer;
    FFilterBlockedContent: Boolean;
    class function Latin1ToUTF8(const S: RawByteString): string;
    class function IsEditorialJunkLine(const ALine: string): Boolean;
    function ParagraphHasBlockedWord(const AParagraph: string): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    // Métodos legados para gerenciamento de linhas de treino (100% preservados)
    procedure AddDataRow(const AInput, AOutput: string);
    procedure Clear;
    function Count: Integer;
    property Items: TList read FItems;

    // Salva no formato padrão JSONL (JSON Lines) para Fine-Tuning de LLMs (OpenAI, Ollama)
    procedure SaveAsJSONL(const AFileName: string);

    // Salva no formato padrão CSV para uso em Redes Neurais clássicas
    procedure SaveAsCSV(const AFileName: string; const ADelimiter: Char = ';');

    // Carrega dados de um arquivo CSV diretamente para matrizes de treinamento compatíveis com TNeuralNetwork
    procedure LoadFromCSV(const AFileName: string; out LInputs, LTargets: TMatrix;
      LInputCols, LTargetCols: Integer; const ADelimiter: Char = ';');

    { Recursos de Curadoria & Base Literária (estilo Machadinho) }
    procedure LoadDefaultMachadoFilter;
    class function CleanLiteraryText(const AText: string; AIsVerse: Boolean = False): string;
    function FilterBlockedParagraphs(const AText: string): string;
    function LoadMachadoCorpusDir(const AMachadoDir: string;
      out ATrainText, AValText: string; out AFileCount: Integer): Boolean;
    procedure BuildContinuationPairsFromCorpus(const ACorpusText: string;
      AMaxPairs: Integer = 500; AContextWords: Integer = 8; ATargetWords: Integer = 10);
    procedure SaveAsNeuroGraphJSON(const AFileName: string;
      const ACategory: string = 'machado_corpus');
    function LoadFromNeuroGraphJSON(const AFileName: string;
      const APartition: string = ''): Integer;
    class function QualityScorePair(const AInput, AOutput: string): Single;
    function FilterLowQualityPairs(AMinScore: Single = 0.45): Integer;

    property BlockedPrefixes: TStringList read FBlockedPrefixes;
  published
    property ValidationSplitMod: Integer read FValidationSplitMod write FValidationSplitMod default 20;
    property ValidationSplitRemainder: Integer read FValidationSplitRemainder write FValidationSplitRemainder default 13;
    property FilterBlockedContent: Boolean read FFilterBlockedContent write FFilterBlockedContent default True;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AI Machine Learning', [TAIDatasetGenerator]);
end;

constructor TDatasetItem.Create(const AInput, AOutput: string);
begin
  inherited Create;
  FInput := AInput;
  FOutput := AOutput;
end;

constructor TAIDatasetGenerator.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TList.Create;
  FBlockedPrefixes := TStringList.Create;
  FValidationSplitMod := 20;
  FValidationSplitRemainder := 13;
  FFilterBlockedContent := True;
  LoadDefaultMachadoFilter;
end;

destructor TAIDatasetGenerator.Destroy;
begin
  Clear;
  FBlockedPrefixes.Free;
  FItems.Free;
  inherited Destroy;
end;

procedure TAIDatasetGenerator.LoadDefaultMachadoFilter;
const
  DEFAULT_TRAVA: array[0..20] of string = (
    'brux', 'feitiç', 'feitic', 'diab', 'endiab', 'demôn', 'demoni',
    'satan', 'satã', 'lúcif', 'lucif', 'belzeb', 'capeta', 'infern',
    'cartoman', 'sortíl', 'sortil', 'crioul', 'mulat', 'mucam', 'negrinh'
  );
var
  I: Integer;
begin
  FBlockedPrefixes.Clear;
  for I := Low(DEFAULT_TRAVA) to High(DEFAULT_TRAVA) do
    FBlockedPrefixes.Add(DEFAULT_TRAVA[I]);
end;

class function TAIDatasetGenerator.Latin1ToUTF8(const S: RawByteString): string;
var
  I, OutLen: Integer;
  B: Byte;
begin
  SetLength(Result, Length(S) * 2);
  OutLen := 0;
  for I := 1 to Length(S) do
  begin
    B := Ord(S[I]);
    if B < $80 then
    begin
      Inc(OutLen);
      Result[OutLen] := Char(B);
    end
    else
    begin
      Inc(OutLen);
      Result[OutLen] := Char($C0 or (B shr 6));
      Inc(OutLen);
      Result[OutLen] := Char($80 or (B and $3F));
    end;
  end;
  SetLength(Result, OutLen);
end;

class function TAIDatasetGenerator.IsEditorialJunkLine(const ALine: string): Boolean;
var
  L: string;
  I: Integer;
  OnlyRoman, OnlyNonWordOrDigit: Boolean;
begin
  L := UTF8LowerCase(Trim(ALine));
  if L = '' then Exit(False);

  if (Pos('edição de refer', L) > 0) or (Pos('edicao de refer', L) > 0) or
     (Pos('publicado originalmente', L) > 0) or (Pos('publicada originalmente', L) > 0) or
     (Pos('obra completa', L) > 0) or (Pos('nova aguilar', L) > 0) or
     (Pos('jackson', L) > 0) or (Pos('literatura brasileira', L) > 0) or
     (Pos('textos literários', L) > 0) or (Pos('textos literarios', L) > 0) or
     (Pos('www.', L) > 0) or (Pos('http', L) > 0) or
     (Pos('ministério', L) > 0) or (Pos('ministerio', L) > 0) then
    Exit(True);

  { Linhas apenas de numeros romanos (ex: IV, XII.) }
  OnlyRoman := True;
  for I := 1 to Length(L) do
    if not (L[I] in ['i', 'v', 'x', 'l', 'c', '.']) then
    begin
      OnlyRoman := False;
      Break;
    end;
  if OnlyRoman then Exit(True);

  { Linhas apenas de simbolos/digitos sem letras }
  OnlyNonWordOrDigit := True;
  for I := 1 to Length(L) do
    if (L[I] in ['a'..'z']) or (Ord(L[I]) >= 128) then
    begin
      OnlyNonWordOrDigit := False;
      Break;
    end;
  Result := OnlyNonWordOrDigit;
end;

class function TAIDatasetGenerator.CleanLiteraryText(const AText: string; AIsVerse: Boolean): string;
const
  PERMITIDOS_ASCII = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,;:!?-''"()'#10;
var
  S, Line, Par, Cleaned, OutStr: string;
  Lines: TStringList;
  I, CPLen: Integer;
  P, PEnd: PChar;
  CP: Cardinal;
  Ch: string;
  PrevDash, PrevSpace, PrevNL: Boolean;
begin
  S := AText;
  { Normalizacao tipografica equivalente a TROCAS do Machadinho }
  S := StringReplace(S, '“', '"', [rfReplaceAll]);
  S := StringReplace(S, '”', '"', [rfReplaceAll]);
  S := StringReplace(S, '«', '"', [rfReplaceAll]);
  S := StringReplace(S, '»', '"', [rfReplaceAll]);
  S := StringReplace(S, '‘', '''', [rfReplaceAll]);
  S := StringReplace(S, '’', '''', [rfReplaceAll]);
  S := StringReplace(S, '´', '''', [rfReplaceAll]);
  S := StringReplace(S, '`', '''', [rfReplaceAll]);
  S := StringReplace(S, '—', '--', [rfReplaceAll]);
  S := StringReplace(S, '–', '--', [rfReplaceAll]);
  S := StringReplace(S, '…', '...', [rfReplaceAll]);
  S := StringReplace(S, #$C2#$A0, ' ', [rfReplaceAll]);
  S := StringReplace(S, #9, ' ', [rfReplaceAll]);
  S := StringReplace(S, #13, '', [rfReplaceAll]);

  Lines := TStringList.Create;
  try
    Lines.Text := S;
    for I := 0 to Lines.Count - 1 do
    begin
      Line := Trim(Lines[I]);
      if IsEditorialJunkLine(Line) then
        Lines[I] := ''
      else
        Lines[I] := Line;
    end;

    if AIsVerse then
      OutStr := Lines.Text
    else
    begin
      { Reconstroi paragrafos separados por linha em branco }
      OutStr := '';
      Par := '';
      for I := 0 to Lines.Count - 1 do
      begin
        if Lines[I] = '' then
        begin
          if Par <> '' then
          begin
            if OutStr <> '' then OutStr := OutStr + #10;
            OutStr := OutStr + Par;
            Par := '';
          end;
        end
        else
        begin
          if Par <> '' then Par := Par + ' ';
          Par := Par + Lines[I];
        end;
      end;
      if Par <> '' then
      begin
        if OutStr <> '' then OutStr := OutStr + #10;
        OutStr := OutStr + Par;
      end;
    end;
  finally
    Lines.Free;
  end;

  { Filtra caracteres fora de PERMITIDOS e colapsa espacos/tracos repetidos }
  Cleaned := '';
  P := PChar(OutStr);
  PEnd := P + Length(OutStr);
  PrevSpace := False;
  PrevNL := False;
  PrevDash := False;
  while P < PEnd do
  begin
    CP := UTF8CodepointToUnicode(P, CPLen);
    if (CPLen <= 0) or (P + CPLen > PEnd) then
    begin
      Inc(P);
      Continue;
    end;
    SetString(Ch, P, CPLen);
    Inc(P, CPLen);

    if (CP < 128) and (Pos(Ch[1], PERMITIDOS_ASCII) > 0) then
    begin
      if Ch = ' ' then
      begin
        if (not PrevSpace) and (not PrevNL) then Cleaned := Cleaned + ' ';
        PrevSpace := True;
        PrevDash := False;
      end
      else if Ch = #10 then
      begin
        if not PrevNL then Cleaned := Cleaned + #10;
        PrevNL := True;
        PrevSpace := False;
        PrevDash := False;
      end
      else if Ch = '-' then
      begin
        { Limita sequencias de tracos a "--" }
        if not (PrevDash and (Length(Cleaned) >= 2) and (Cleaned[Length(Cleaned)] = '-') and (Cleaned[Length(Cleaned) - 1] = '-')) then
          Cleaned := Cleaned + '-';
        PrevDash := True;
        PrevSpace := False;
        PrevNL := False;
      end
      else
      begin
        Cleaned := Cleaned + Ch;
        PrevSpace := False;
        PrevNL := False;
        PrevDash := False;
      end;
    end
    else if ((CP >= $00C0) and (CP <= $00FF)) or (CP = $00BA) or (CP = $00AA) then
    begin
      Cleaned := Cleaned + Ch;
      PrevSpace := False;
      PrevNL := False;
      PrevDash := False;
    end;
  end;

  Result := Trim(Cleaned);
end;

function TAIDatasetGenerator.ParagraphHasBlockedWord(const AParagraph: string): Boolean;
var
  LowerP, WordBuf: string;
  P, PEnd: PChar;
  CPLen, I: Integer;
  CP: Cardinal;
  Ch: string;
begin
  Result := False;
  if (not FFilterBlockedContent) or (FBlockedPrefixes.Count = 0) then Exit;

  LowerP := UTF8LowerCase(AParagraph);
  P := PChar(LowerP);
  PEnd := P + Length(LowerP);
  WordBuf := '';

  while P <= PEnd do
  begin
    if P < PEnd then
    begin
      CP := UTF8CodepointToUnicode(P, CPLen);
      if (CPLen <= 0) or (P + CPLen > PEnd) then CPLen := 1;
    end
    else
    begin
      CP := 32;
      CPLen := 1;
    end;

    if ((CP >= Ord('a')) and (CP <= Ord('z'))) or
       ((CP >= Ord('0')) and (CP <= Ord('9'))) or
       ((CP >= $00C0) and (CP <= $00FF)) then
    begin
      SetString(Ch, P, CPLen);
      WordBuf := WordBuf + Ch;
    end
    else if WordBuf <> '' then
    begin
      for I := 0 to FBlockedPrefixes.Count - 1 do
        if (FBlockedPrefixes[I] <> '') and (Pos(FBlockedPrefixes[I], WordBuf) = 1) then
          Exit(True);
      WordBuf := '';
    end;

    Inc(P, CPLen);
  end;
end;

function TAIDatasetGenerator.FilterBlockedParagraphs(const AText: string): string;
var
  Lines, OutLines: TStringList;
  I: Integer;
begin
  if (not FFilterBlockedContent) or (FBlockedPrefixes.Count = 0) then
    Exit(AText);

  Lines := TStringList.Create;
  OutLines := TStringList.Create;
  try
    Lines.Text := AText;
    for I := 0 to Lines.Count - 1 do
      if (Trim(Lines[I]) <> '') and (not ParagraphHasBlockedWord(Lines[I])) then
        OutLines.Add(Lines[I]);
    Result := OutLines.Text;
  finally
    OutLines.Free;
    Lines.Free;
  end;
end;

function TAIDatasetGenerator.LoadMachadoCorpusDir(const AMachadoDir: string;
  out ATrainText, AValText: string; out AFileCount: Integer): Boolean;
const
  GENEROS: array[0..6] of string = (
    'romance', 'contos', 'cronica', 'teatro', 'critica', 'miscelanea', 'poesia'
  );
var
  BaseDir, GenDir, RawStr, Cleaned: string;
  Files, TrainList, ValList: TStringList;
  SR: TSearchRec;
  G, I: Integer;
  FS: TFileStream;
  RawBytes: RawByteString;
  IsVerse: Boolean;
begin
  Result := False;
  ATrainText := '';
  AValText := '';
  AFileCount := 0;

  BaseDir := IncludeTrailingPathDelimiter(AMachadoDir);
  if DirectoryExists(BaseDir + 'machado') then
    BaseDir := BaseDir + 'machado' + DirectorySeparator;

  Files := TStringList.Create;
  TrainList := TStringList.Create;
  ValList := TStringList.Create;
  try
    for G := Low(GENEROS) to High(GENEROS) do
    begin
      GenDir := BaseDir + GENEROS[G] + DirectorySeparator;
      if not DirectoryExists(GenDir) then Continue;
      if FindFirst(GenDir + '*.txt', faAnyFile, SR) = 0 then
      begin
        repeat
          if (SR.Attr and faDirectory) = 0 then
            Files.Add(GenDir + SR.Name);
        until FindNext(SR) <> 0;
        FindClose(SR);
      end;
    end;

    { Fallback: se o usuario apontou diretamente para uma pasta de .txt }
    if Files.Count = 0 then
    begin
      if FindFirst(BaseDir + '*.txt', faAnyFile, SR) = 0 then
      begin
        repeat
          if (SR.Attr and faDirectory) = 0 then
            Files.Add(BaseDir + SR.Name);
        until FindNext(SR) <> 0;
        FindClose(SR);
      end;
    end;

    Files.Sort;
    AFileCount := Files.Count;
    if AFileCount = 0 then Exit;

    for I := 0 to Files.Count - 1 do
    begin
      FS := TFileStream.Create(Files[I], fmOpenRead or fmShareDenyWrite);
      try
        SetLength(RawBytes, FS.Size);
        if FS.Size > 0 then
          FS.ReadBuffer(RawBytes[1], FS.Size);
      finally
        FS.Free;
      end;
      RawStr := Latin1ToUTF8(RawBytes);
      IsVerse := Pos(DirectorySeparator + 'poesia' + DirectorySeparator, LowerCase(Files[I])) > 0;
      Cleaned := FilterBlockedParagraphs(CleanLiteraryText(RawStr, IsVerse));
      if Cleaned = '' then Continue;

      { Split deterministico por arquivo inteiro (sem vazamento) }
      if (FValidationSplitMod > 1) and ((I mod FValidationSplitMod) = FValidationSplitRemainder) then
        ValList.Add(Cleaned)
      else
        TrainList.Add(Cleaned);
    end;

    ATrainText := TrainList.Text;
    AValText := ValList.Text;
    Result := (ATrainText <> '');
  finally
    ValList.Free;
    TrainList.Free;
    Files.Free;
  end;
end;

procedure TAIDatasetGenerator.BuildContinuationPairsFromCorpus(const ACorpusText: string;
  AMaxPairs: Integer; AContextWords: Integer; ATargetWords: Integer);
var
  Lines, Words: TStringList;
  I, J, PairCount, EndCtx, EndTgt: Integer;
  Q, A: string;
begin
  if AContextWords < 2 then AContextWords := 2;
  if ATargetWords < 2 then ATargetWords := 2;
  if AMaxPairs < 1 then AMaxPairs := 100;

  Lines := TStringList.Create;
  Words := TStringList.Create;
  try
    Lines.Text := ACorpusText;
    PairCount := 0;
    for I := 0 to Lines.Count - 1 do
    begin
      if PairCount >= AMaxPairs then Break;
      Words.Clear;
      ExtractStrings([' '], [], PChar(Trim(Lines[I])), Words);
      if Words.Count < AContextWords + ATargetWords then Continue;

      EndCtx := AContextWords - 1;
      EndTgt := Min(Words.Count - 1, AContextWords + ATargetWords - 1);

      Q := '';
      for J := 0 to EndCtx do
      begin
        if J > 0 then Q := Q + ' ';
        Q := Q + Words[J];
      end;

      A := '';
      for J := EndCtx + 1 to EndTgt do
      begin
        if A <> '' then A := A + ' ';
        A := A + Words[J];
      end;

      if (Q <> '') and (A <> '') then
      begin
        AddDataRow(Q, A);
        Inc(PairCount);
      end;
    end;
  finally
    Words.Free;
    Lines.Free;
  end;
end;

procedure TAIDatasetGenerator.SaveAsNeuroGraphJSON(const AFileName: string;
  const ACategory: string);
var
  Root, ExObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  Item: TDatasetItem;
  SL: TStringList;
begin
  Root := TJSONObject.Create;
  try
    Arr := TJSONArray.Create;
    for I := 0 to FItems.Count - 1 do
    begin
      Item := TDatasetItem(FItems[I]);
      ExObj := TJSONObject.Create;
      ExObj.Add('question', Item.Input);
      ExObj.Add('answer', Item.Output);
      ExObj.Add('category', ACategory);
      Arr.Add(ExObj);
    end;
    Root.Add('examples', Arr);

    SL := TStringList.Create;
    try
      SL.Text := Root.FormatJSON;
      SL.SaveToFile(AFileName);
    finally
      SL.Free;
    end;
  finally
    Root.Free;
  end;
end;

function TAIDatasetGenerator.LoadFromNeuroGraphJSON(const AFileName: string;
  const APartition: string): Integer;
var
  SL: TStringList;
  Data: TJSONData;
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: Integer;
  Q, A: string;
begin
  Result := 0;
  if not FileExists(AFileName) then Exit;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(AFileName);
    Data := GetJSON(SL.Text);
    try
      Arr := nil;
      if Data.JSONType = jtArray then
        Arr := TJSONArray(Data)
      else if Data.JSONType = jtObject then
      begin
        if (APartition <> '') and (TJSONObject(Data).Find(APartition) is TJSONArray) then
          Arr := TJSONObject(Data).Arrays[APartition]
        else if TJSONObject(Data).Find('examples') is TJSONArray then
          Arr := TJSONObject(Data).Arrays['examples'];
      end;
      if Arr = nil then Exit;
      for I := 0 to Arr.Count - 1 do
      begin
        if Arr.Items[I].JSONType <> jtObject then Continue;
        Obj := TJSONObject(Arr.Items[I]);
        Q := Trim(Obj.Get('question', ''));
        A := Trim(Obj.Get('answer', ''));
        if Q <> '' then
        begin
          AddDataRow(Q, A);
          Inc(Result);
        end;
      end;
    finally
      Data.Free;
    end;
  finally
    SL.Free;
  end;
end;

class function TAIDatasetGenerator.QualityScorePair(const AInput, AOutput: string): Single;
var
  InTrim, OutTrim, LastWord: string;
  Words, Uniq: TStringList;
  I: Integer;
  UniqueRatio: Single;
begin
  InTrim := Trim(AInput);
  OutTrim := Trim(AOutput);
  if (Length(InTrim) < 2) or (Length(OutTrim) < 2) then Exit(0.0);
  if UTF8LowerCase(InTrim) = UTF8LowerCase(OutTrim) then Exit(0.1);

  Result := 1.0;
  Words := TStringList.Create;
  Uniq := TStringList.Create;
  Uniq.Sorted := True;
  Uniq.Duplicates := dupIgnore;
  try
    ExtractStrings([' ', #9, #10, #13], [], PChar(OutTrim), Words);
    if Words.Count = 0 then Exit(0.0);
    if Words.Count > 55 then Result := Result - 0.35;

    for I := 0 to Words.Count - 1 do
      Uniq.Add(UTF8LowerCase(Words[I]));
    UniqueRatio := Uniq.Count / Words.Count;
    if (Words.Count >= 6) and (UniqueRatio < 0.45) then
      Result := Result - 0.40;

    { Penaliza respostas truncadas terminando em conectivo solto }
    LastWord := UTF8LowerCase(Words[Words.Count - 1]);
    if (LastWord = 'e') or (LastWord = 'de') or (LastWord = 'da') or (LastWord = 'do') or
       (LastWord = 'a') or (LastWord = 'o') or (LastWord = 'que') or (LastWord = 'para') or
       (LastWord = 'com') or (LastWord = 'em') or (LastWord = 'por') or (LastWord = 'então') then
      Result := Result - 0.35;

    if (Pos('http', UTF8LowerCase(OutTrim)) > 0) or (Pos('www.', UTF8LowerCase(OutTrim)) > 0) then
      Result := Result - 0.40;
  finally
    Uniq.Free;
    Words.Free;
  end;
  Result := EnsureRange(Result, 0.0, 1.0);
end;

function TAIDatasetGenerator.FilterLowQualityPairs(AMinScore: Single): Integer;
var
  I: Integer;
  Item: TDatasetItem;
begin
  Result := 0;
  for I := FItems.Count - 1 downto 0 do
  begin
    Item := TDatasetItem(FItems[I]);
    if (QualityScorePair(Item.Input, Item.Output) < AMinScore) or
       (FFilterBlockedContent and (ParagraphHasBlockedWord(Item.Input) or ParagraphHasBlockedWord(Item.Output))) then
    begin
      Item.Free;
      FItems.Delete(I);
      Inc(Result);
    end;
  end;
end;

procedure TAIDatasetGenerator.AddDataRow(const AInput, AOutput: string);
begin
  FItems.Add(TDatasetItem.Create(AInput, AOutput));
end;

procedure TAIDatasetGenerator.Clear;
var
  i: Integer;
begin
  for i := 0 to FItems.Count - 1 do
    TDatasetItem(FItems[i]).Free;
  FItems.Clear;
end;

function TAIDatasetGenerator.Count: Integer;
begin
  Result := FItems.Count;
end;

procedure TAIDatasetGenerator.SaveAsJSONL(const AFileName: string);
var
  F: TextFile;
  i: Integer;
  Item: TDatasetItem;
  RootObj, MsgSystem, MsgUser, MsgAssistant: TJSONObject;
  MsgsArray: TJSONArray;
  JSONLine: string;
begin
  AssignFile(F, AFileName);
  Rewrite(F);
  try
    for i := 0 to FItems.Count - 1 do
    begin
      Item := TDatasetItem(FItems[i]);

      // Formato oficial do OpenAI fine-tuning: {"messages": [{"role": "system", "content": "You are..."}, {"role": "user", "content": "..."}, {"role": "assistant", "content": "..."}]}
      RootObj := TJSONObject.Create;
      try
        MsgsArray := TJSONArray.Create;
        RootObj.Add('messages', MsgsArray);

        MsgSystem := TJSONObject.Create;
        MsgSystem.Add('role', 'system');
        MsgSystem.Add('content', 'Você é um assistente de IA.');
        MsgsArray.Add(MsgSystem);

        MsgUser := TJSONObject.Create;
        MsgUser.Add('role', 'user');
        MsgUser.Add('content', Item.Input);
        MsgsArray.Add(MsgUser);

        MsgAssistant := TJSONObject.Create;
        MsgAssistant.Add('role', 'assistant');
        MsgAssistant.Add('content', Item.Output);
        MsgsArray.Add(MsgAssistant);

        JSONLine := RootObj.AsJSON;
        Writeln(F, JSONLine);
      finally
        RootObj.Free;
      end;
    end;
  finally
    CloseFile(F);
  end;
end;

procedure TAIDatasetGenerator.SaveAsCSV(const AFileName: string; const ADelimiter: Char);
var
  F: TextFile;
  i: Integer;
  Item: TDatasetItem;
begin
  AssignFile(F, AFileName);
  Rewrite(F);
  try
    // Cabeçalho
    Writeln(F, 'input' + ADelimiter + 'output');
    for i := 0 to FItems.Count - 1 do
    begin
      Item := TDatasetItem(FItems[i]);
      Writeln(F, StringReplace(Item.Input, ADelimiter, ' ', [rfReplaceAll]) +
        ADelimiter +
        StringReplace(Item.Output, ADelimiter, ' ', [rfReplaceAll]));
    end;
  finally
    CloseFile(F);
  end;
end;

procedure TAIDatasetGenerator.LoadFromCSV(const AFileName: string; out LInputs, LTargets: TMatrix;
  LInputCols, LTargetCols: Integer; const ADelimiter: Char);
var
  F: TextFile;
  Line: string;
  Parts: TStringList;
  RowIndex, Col: Integer;
begin
  SetLength(LInputs, 0);
  SetLength(LTargets, 0);

  if not FileExists(AFileName) then
    raise Exception.CreateFmt('Arquivo de treino CSV não encontrado: %s', [AFileName]);

  Parts := TStringList.Create;
  try
    AssignFile(F, AFileName);
    Reset(F);
    try
      // Pula a primeira linha de cabeçalho
      if not Eof(F) then
        Readln(F, Line);

      RowIndex := 0;
      while not Eof(F) do
      begin
        Readln(F, Line);
        if Trim(Line) = '' then
          Continue;

        Parts.Clear;
        ExtractStrings([ADelimiter], [], PChar(Line), Parts);
        if Parts.Count < (LInputCols + LTargetCols) then
          Continue;

        SetLength(LInputs, RowIndex + 1);
        SetLength(LInputs[RowIndex], LInputCols);

        SetLength(LTargets, RowIndex + 1);
        SetLength(LTargets[RowIndex], LTargetCols);

        for Col := 0 to LInputCols - 1 do
          LInputs[RowIndex, Col] := StrToFloatDef(Parts[Col], 0.0);

        for Col := 0 to LTargetCols - 1 do
          LTargets[RowIndex, Col] := StrToFloatDef(Parts[LInputCols + Col], 0.0);

        Inc(RowIndex);
      end;
    finally
      CloseFile(F);
    end;
  finally
    Parts.Free;
  end;
end;

initialization
  {$I aidatasetgenerator_icon.lrs}

end.
