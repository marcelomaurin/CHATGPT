program test_aidocxwriter;

{ Teste de console (sem LCL) do TAIDOCXWriter: abre o que gravou e confere as
  partes, o XML, as imagens, o sumario e o rodape.
  Compilar: fpc -Fu"../pacote/AI Output" test_aidocxwriter.lpr
  Com um nome de arquivo no parametro, deixa o documento gravado ali. }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cwstring,{$ENDIF} Classes, SysUtils, Zipper, DOM, XMLRead, FPImage, FPWritePNG, FPWriteJPEG, aidocxwriter;

type
  TReader = class
    Names: TStringList;               // nome -> TMemoryStream
    constructor Create(const AFile: string);
    destructor Destroy; override;
    procedure CreateStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure DoneStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    function Text(const AName: string): string;
    function GoodXML(const AName: string): Boolean;
  end;

var
  Passed, Failed: Integer;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

constructor TReader.Create(const AFile: string);
var Z: TUnZipper;
begin
  Names := TStringList.Create; Names.OwnsObjects := True;
  Z := TUnZipper.Create;
  try
    Z.FileName := AFile; Z.OnCreateStream := @CreateStream; Z.OnDoneStream := @DoneStream; Z.UnZipAllFiles;
  finally Z.Free; end;
end;

destructor TReader.Destroy;
begin
  Names.Free;
  inherited Destroy;
end;

procedure TReader.CreateStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream := TMemoryStream.Create;
end;

procedure TReader.DoneStream(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream.Position := 0; Names.AddObject(AItem.ArchiveFileName, AStream); AStream := nil;
end;

function TReader.Text(const AName: string): string;
var M: TMemoryStream;
begin
  Result := '';
  if Names.IndexOf(AName) < 0 then Exit;
  M := TMemoryStream(Names.Objects[Names.IndexOf(AName)]);
  SetString(Result, PChar(M.Memory), M.Size);
end;

function TReader.GoodXML(const AName: string): Boolean;
var S: TStringStream; D: TXMLDocument;
begin
  Result := False; D := nil;
  S := TStringStream.Create(Text(AName));
  try
    try ReadXMLFile(D, S); Result := D <> nil; except on E: Exception do Writeln(AName, ': ', E.Message); end;
  finally D.Free; S.Free; end;
end;

procedure MakeImage(const AFile: string; W, H: Integer);
var I: TFPMemoryImage; X, Y: Integer; Wr: TFPCustomImageWriter;
begin
  I := TFPMemoryImage.Create(W, H);
  if ExtractFileExt(AFile) = '.png' then Wr := TFPWriterPNG.Create else Wr := TFPWriterJPEG.Create;
  try
    for Y := 0 to H - 1 do for X := 0 to W - 1 do I.Colors[X, Y] := FPColor($2000, X * 65535 div W, Y * 65535 div H);
    I.SaveToFile(AFile, Wr);
  finally Wr.Free; I.Free; end;
end;

const
  PARTS: array[0..6] of string = ('[Content_Types].xml', '_rels/.rels', 'word/_rels/document.xml.rels', 'docProps/core.xml', 'word/styles.xml', 'word/footer1.xml', 'word/document.xml');
  MADE: array[0..4] of string = ('larga.png', 'pequena.jpg', 'falsa.png', 'simples.docx', 'Braço, versão 1.docx');
var
  W: TAIDOCXWriter; R: TReader; Dir, F, D, N: string; L: TStringList; Size: Int64; SR: TSearchRec;
begin
  Passed := 0; Failed := 0;
  Dir := GetTempDir + Format('docx_%d_%d', [GetProcessID, GetTickCount64]) + PathDelim; ForceDirectories(Dir);
  F := Dir + 'Braço, versão 1.docx';
  if ParamCount > 0 then F := ParamStr(1);
  MakeImage(Dir + 'larga.png', 2000, 500); MakeImage(Dir + 'pequena.jpg', 96, 48);
  L := TStringList.Create; L.Text := 'nao sou imagem'; L.SaveToFile(Dir + 'falsa.png'); L.Free;
  W := TAIDOCXWriter.Create;
  try
    W.Title := 'Braço'; W.Author := 'Ana & Bia'; W.ContentsTitle := 'Sumário'; W.FooterText := 'Braço, versão 1'; W.PageNumbers := True;
    W.AddTitle('Braço para tampinhas');
    W.AddCaption('Versão 1');
    W.AddHeading('1. O que é <isto> & aquilo');
    W.AddParagraph('Coração, ação e "aspas".'#10'Outra linha.'#1);
    W.AddHeading('2. Medidas');
    W.AddTable(['ID', 'Valor'], ['RQ-01', '200 mm', 'RQ-02'], 2, [1, 4]);
    W.AddTable(['A', 'B'], [], 2);
    Check(W.AddImage(Dir + 'larga.png') and W.AddImage(Dir + 'pequena.jpg'), 'PNG e JPEG: ' + W.LastError);
    Check(not W.AddImage(Dir + 'falsa.png') and (W.LastError <> ''), 'arquivo que nao e imagem e recusado');
    Check(not W.AddImage(Dir + 'nada.png') and (W.LastError <> ''), 'arquivo que falta e recusado');
    W.AddCaption('A imagem');
    Check(W.SaveToFile(F), 'gravou com acento no nome: ' + W.LastError);
    R := TReader.Create(F);
    try
      for N in PARTS do
        Check(R.GoodXML(N), N + ' e XML valido');
      D := R.Text('word/document.xml');
      Check((R.Names.IndexOf('word/media/image1.png') >= 0) and (R.Names.IndexOf('word/media/image2.jpeg') >= 0) and (R.Names.Count = 9), 'as duas imagens dentro');
      Check((Pos('cx="5760000" cy="1440000"', D) > 0) and (Pos('cx="914400" cy="457200"', D) > 0), 'a larga cabe em 160 mm e a pequena nao cresce');
      Check((Pos('rImg2', R.Text('word/_rels/document.xml.rels')) > 0) and (Pos('r:embed="rImg2"', D) > 0), 'cada imagem ligada ao seu arquivo');
      Check((Pos('Coração, ação e &quot;aspas&quot;.', D) > 0) and (Pos('<w:br/>', D) > 0) and (Pos(#1, D) = 0), 'acentos, quebra de linha e sem controle');
      Check((Pos('TOC \o', D) > 0) and (Pos('w:anchor="_Toc3"', D) > 0) and (Pos('w:name="_Toc3"', D) > 0) and (Pos('Sumário', D) < Pos('Coração', D)) and
        (Pos('Sumário', D) > Pos('tampinhas', D)), 'sumario preenchido, com link, depois do titulo');
      Check((Pos('<w:rPr><w:b/></w:rPr>', D) > 0) and (Pos('<w:r><w:b/>', D) = 0) and (Pos('w:tblHeader', D) > 0) and (Pos('<w:insideV ', D) > 0), 'titulo da tabela em negrito, do jeito que o Word aceita');
      Check((Pos('<w:gridCol w:w="1927"/>', D) > 0) and (Pos('<w:gridCol w:w="7710"/>', D) > 0), 'largura das colunas na proporcao pedida');
      Check((Pos(' PAGE ', R.Text('word/footer1.xml')) > 0) and (Pos('versão 1', R.Text('word/footer1.xml')) > 0) and (Pos('footerReference', D) > 0), 'rodape com o numero da pagina');
      Check(Pos('Ana &amp; Bia', R.Text('docProps/core.xml')) > 0, 'autor');
    finally R.Free; end;
    { o de sempre continua: sem sumario, rodape nem imagem }
    W.Clear; W.ContentsTitle := ''; W.FooterText := ''; W.PageNumbers := False;
    W.AddHeading('T', 9); W.AddParagraph('p');
    Check(W.SaveToFile(Dir + 'simples.docx'), 'simples');
    R := TReader.Create(Dir + 'simples.docx');
    try Check((R.Names.Count = 6) and R.GoodXML('word/document.xml') and (Pos('Heading6', R.Text('word/document.xml')) > 0), 'documento simples'); finally R.Free; end;
    Size := 0;
    if FindFirst(Dir + 'simples.docx', faAnyFile, SR) = 0 then begin Size := SR.Size; FindClose(SR); end;
    Check((Size > 0) and not W.SaveToFile(Dir + 'nao' + PathDelim + 'existe' + PathDelim + 'x.docx') and (W.LastError <> ''), 'pasta que nao existe');
  finally W.Free; end;
  for N in MADE do DeleteFile(Dir + N);
  RemoveDir(Dir);
  if Failed = 0 then Writeln(Format('PASS: %d checks (partes, XML, imagens, sumario, rodape)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.
