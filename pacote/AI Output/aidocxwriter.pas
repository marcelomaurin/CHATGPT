unit aidocxwriter;

{ Escreve um .docx do zero, sem Word instalado: titulos, paragrafos, tabelas,
  imagens (PNG e JPEG), sumario com links e rodape com numero de pagina.

  O sumario ja sai preenchido, com link para cada titulo; no Word, "Atualizar
  campo" acrescenta os numeros de pagina. O arquivo so e gravado depois de
  montado por inteiro na memoria. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Zipper;

type
  { TAIDOCXElement }
  TAIDOCXElementType = (etHeading, etParagraph, etTable, etImage, etCaption, etTitle, etPageBreak);

  TAIDOCXElement = record
    ElementType: TAIDOCXElementType;
    Text: string;
    Level: Integer;
    Headers: array of string;
    Rows: array of string;
    Cols: Integer;
    Widths: array of Integer;    // tabela: proporcao das colunas; vazio = iguais
    Image: Integer;              // etImage: qual delas
    WidthEMU, HeightEMU: Int64;
  end;

  TAIDOCXImage = record
    Data: TMemoryStream;
    Ext: string;
  end;

  { TAIDOCXWriter }

  TAIDOCXWriter = class
  private
    FTitle: string;
    FAuthor: string;
    FElements: array of TAIDOCXElement;
    FImages: array of TAIDOCXImage;
    FContentsTitle, FFooterText, FLastError: string;
    FPageNumbers: Boolean;
    function NewElement(AType: TAIDOCXElementType; const AText: string): Integer;
    function RunXML(const AText, AProps: string): string;
    function BuildContentsXML: string;
    function BuildFooterXML: string;
    function XMLEncode(const AText: string): string;
    function BuildContentTypesXML: string;
    function BuildRelsXML: string;
    function BuildWordRelsXML: string;
    function BuildCoreXML: string;
    function BuildStylesXML: string;
    function BuildDocumentXML: string;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;
    procedure AddHeading(const AText: string; ALevel: Integer = 1);
    procedure AddParagraph(const AText: string);
    procedure AddTable(const AHeaders: array of string; const ARows: array of string; ACols: Integer); overload;
    { AWidths: proporcao de cada coluna, por exemplo [1, 4, 2] }
    procedure AddTable(const AHeaders: array of string; const ARows: array of string; ACols: Integer; const AWidths: array of Integer); overload;
    { titulo do documento, fora do sumario }
    procedure AddTitle(const AText: string);
    { linha menor e cinza: legenda, nota, data }
    procedure AddCaption(const AText: string);
    procedure AddPageBreak;
    { PNG ou JPEG, no tamanho original ate a largura maxima. False diz o motivo em LastError }
    function AddImage(const AFileName: string; AMaxWidthMM: Integer = 160; AMaxHeightMM: Integer = 200): Boolean;
    procedure SaveToStream(AStream: TStream);
    function SaveToFile(const AFileName: string): Boolean;

    property Title: string read FTitle write FTitle;
    property Author: string read FAuthor write FAuthor;
    { com texto, escreve o sumario com este titulo depois do titulo do documento (ou no comeco) }
    property ContentsTitle: string read FContentsTitle write FContentsTitle;
    property FooterText: string read FFooterText write FFooterText;
    property PageNumbers: Boolean read FPageNumbers write FPageNumbers;
    property LastError: string read FLastError;
  end;

implementation

constructor TAIDOCXWriter.Create;
begin
  inherited Create;
  FTitle := 'Document';
  FAuthor := 'Antigravity AI Suite';
  Clear;
end;

destructor TAIDOCXWriter.Destroy;
begin
  Clear;
  inherited Destroy;
end;

{ lado da imagem em pixels e a resolucao, lidos do proprio arquivo }
function ReadImageSize(S: TStream; out AExt: string; out W, H: Integer; out ADpi: Double): Boolean;
var B: array[0..7] of Byte; N, L: Integer;

  function U16: Integer;
  begin S.ReadBuffer(B, 2); Result := B[0] * 256 + B[1]; end;
  function U32: Int64;
  begin S.ReadBuffer(B, 4); Result := Int64(B[0]) * 16777216 + B[1] * 65536 + B[2] * 256 + B[3]; end;

begin
  Result := False; AExt := ''; W := 0; H := 0; ADpi := 96;
  try
    S.Position := 0;
    if S.Read(B, 8) < 8 then Exit;
    if (B[0] = $89) and (B[1] = Ord('P')) and (B[2] = Ord('N')) and (B[3] = Ord('G')) then
    begin
      AExt := 'png';
      S.Position := 16; W := U32; H := U32;
    end
    else if (B[0] = $FF) and (B[1] = $D8) then
    begin
      AExt := 'jpeg'; S.Position := 2;
      repeat
        S.ReadBuffer(B, 1);
        if B[0] <> $FF then Exit;
        repeat S.ReadBuffer(B, 1); until B[0] <> $FF;
        N := B[0];
        if N in [$01, $D0..$D8] then Continue;
        if N in [$D9, $DA] then Exit;
        L := U16;
        if (N in [$C0..$CF]) and not (N in [$C4, $C8, $CC]) then
        begin
          S.ReadBuffer(B, 1); H := U16; W := U16; Break;
        end;
        S.Seek(L - 2, soCurrent);
      until False;
    end;
    Result := (W > 0) and (H > 0);
  except
    on E: EStreamError do Result := False;
  end;
end;

procedure TAIDOCXWriter.Clear;
var I: Integer;
begin
  SetLength(FElements, 0);
  for I := 0 to High(FImages) do FImages[I].Data.Free;
  SetLength(FImages, 0);
  FLastError := '';
end;

function TAIDOCXWriter.XMLEncode(const AText: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := '';
  for I := 1 to Length(AText) do
  begin
    Ch := AText[I];
    case Ch of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
      '''': Result := Result + '&apos;';
      { o XML nao aceita outros caracteres de controle: o Word recusaria o arquivo }
      #0..#8, #11, #12, #14..#31: ;
    else
      Result := Result + Ch;
    end;
  end;
end;

{ um trecho de texto; quebra de linha e tabulacao viram os elementos do Word }
function TAIDOCXWriter.RunXML(const AText, AProps: string): string;
var S: string;
begin
  S := StringReplace(AText, #13, '', [rfReplaceAll]);
  S := XMLEncode(S);
  S := StringReplace(S, #10, '</w:t><w:br/><w:t xml:space="preserve">', [rfReplaceAll]);
  S := StringReplace(S, #9, '</w:t><w:tab/><w:t xml:space="preserve">', [rfReplaceAll]);
  Result := '<w:r>';
  if AProps <> '' then Result := Result + '<w:rPr>' + AProps + '</w:rPr>';
  Result := Result + '<w:t xml:space="preserve">' + S + '</w:t></w:r>';
end;

function TAIDOCXWriter.NewElement(AType: TAIDOCXElementType; const AText: string): Integer;
begin
  Result := Length(FElements);
  SetLength(FElements, Result + 1);
  FElements[Result] := Default(TAIDOCXElement);
  FElements[Result].ElementType := AType;
  FElements[Result].Text := AText;
end;

procedure TAIDOCXWriter.AddHeading(const AText: string; ALevel: Integer);
var Idx: Integer;
begin
  if ALevel < 1 then ALevel := 1;
  if ALevel > 6 then ALevel := 6;
  Idx := NewElement(etHeading, AText);     { antes: a lista muda de lugar ao crescer }
  FElements[Idx].Level := ALevel;
end;

procedure TAIDOCXWriter.AddParagraph(const AText: string);
begin
  NewElement(etParagraph, AText);
end;

procedure TAIDOCXWriter.AddTitle(const AText: string);
begin
  NewElement(etTitle, AText);
end;

procedure TAIDOCXWriter.AddCaption(const AText: string);
begin
  NewElement(etCaption, AText);
end;

procedure TAIDOCXWriter.AddPageBreak;
begin
  NewElement(etPageBreak, '');
end;

procedure TAIDOCXWriter.AddTable(const AHeaders: array of string; const ARows: array of string; ACols: Integer);
begin
  AddTable(AHeaders, ARows, ACols, []);
end;

procedure TAIDOCXWriter.AddTable(const AHeaders: array of string; const ARows: array of string; ACols: Integer; const AWidths: array of Integer);
var
  Idx, I: Integer;
begin
  if ACols <= 0 then Exit;
  Idx := NewElement(etTable, '');
  FElements[Idx].Cols := ACols;
  SetLength(FElements[Idx].Headers, Length(AHeaders));
  for I := 0 to High(AHeaders) do
    FElements[Idx].Headers[I] := AHeaders[I];
  SetLength(FElements[Idx].Rows, Length(ARows));
  for I := 0 to High(ARows) do
    FElements[Idx].Rows[I] := ARows[I];
  SetLength(FElements[Idx].Widths, Length(AWidths));
  for I := 0 to High(AWidths) do
    FElements[Idx].Widths[I] := AWidths[I];
end;

function TAIDOCXWriter.AddImage(const AFileName: string; AMaxWidthMM: Integer; AMaxHeightMM: Integer): Boolean;
const EMU_MM = 36000;
var M: TMemoryStream; W, H, Idx: Integer; Ext: string; Dpi, F: Double; EW, EH: Double;
begin
  Result := False; FLastError := '';
  M := TMemoryStream.Create;
  try
    try
      M.LoadFromFile(AFileName);
    except
      on E: Exception do begin FLastError := E.Message; Exit; end;
    end;
    if not ReadImageSize(M, Ext, W, H, Dpi) then
    begin FLastError := AFileName + ': so PNG e JPEG'; Exit; end;
    EW := W / Dpi * 914400; EH := H / Dpi * 914400; F := 1;
    if EW > Int64(AMaxWidthMM) * EMU_MM then F := Int64(AMaxWidthMM) * EMU_MM / EW;
    if EH * F > Int64(AMaxHeightMM) * EMU_MM then F := Int64(AMaxHeightMM) * EMU_MM / EH;
    SetLength(FImages, Length(FImages) + 1);
    FImages[High(FImages)].Data := M; FImages[High(FImages)].Ext := Ext;
    M := nil;
    Idx := NewElement(etImage, ExtractFileName(AFileName));
    FElements[Idx].Image := High(FImages);
    FElements[Idx].WidthEMU := Round(EW * F); FElements[Idx].HeightEMU := Round(EH * F);
    Result := True;
  finally
    M.Free;
  end;
end;

const
  NS = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' +
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ' +
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" ' +
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' +
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';
  XML_HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + #13#10;
  PAGE_TEXT = 9638;      { largura util do A4 com margem de 2 cm, em vigesimos de ponto }

function TAIDOCXWriter.BuildContentTypesXML: string;
begin
  Result := XML_HEAD +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' + #13#10 +
    '  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' + #13#10 +
    '  <Default Extension="xml" ContentType="application/xml"/>' + #13#10 +
    '  <Default Extension="png" ContentType="image/png"/>' + #13#10 +
    '  <Default Extension="jpeg" ContentType="image/jpeg"/>' + #13#10 +
    '  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' + #13#10 +
    '  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' + #13#10;
  if FPageNumbers or (FFooterText <> '') then
    Result := Result + '  <Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' + #13#10;
  Result := Result +
    '  <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>' + #13#10 +
    '</Types>';
end;

function TAIDOCXWriter.BuildRelsXML: string;
begin
  Result := XML_HEAD +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + #13#10 +
    '  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' + #13#10 +
    '  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>' + #13#10 +
    '</Relationships>';
end;

function TAIDOCXWriter.BuildWordRelsXML: string;
var I: Integer;
begin
  Result := XML_HEAD +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + #13#10 +
    '  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' + #13#10;
  if FPageNumbers or (FFooterText <> '') then
    Result := Result + '  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>' + #13#10;
  for I := 0 to High(FImages) do
    Result := Result + Format('  <Relationship Id="rImg%d" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image%d.%s"/>' + #13#10,
      [I + 1, I + 1, FImages[I].Ext]);
  Result := Result + '</Relationships>';
end;

function TAIDOCXWriter.BuildCoreXML: string;
begin
  Result := XML_HEAD +
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" ' +
    'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">' + #13#10 +
    '  <dc:title>' + XMLEncode(FTitle) + '</dc:title>' + #13#10 +
    '  <dc:creator>' + XMLEncode(FAuthor) + '</dc:creator>' + #13#10 +
    '</cp:coreProperties>';
end;

function TAIDOCXWriter.BuildStylesXML: string;
const SIZES: array[1..6] of Integer = (32, 26, 24, 22, 22, 22);
var
  I: Integer;
begin
  Result := XML_HEAD + '<w:styles ' + NS + '>' + #13#10 +
    '  <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault>' +
    '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>' + #13#10 +
    '  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>' + #13#10;
  for I := 1 to 6 do
    Result := Result +
      Format('  <w:style w:type="paragraph" w:styleId="Heading%d"><w:name w:val="heading %d"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' +
        '<w:pPr><w:keepNext/><w:spacing w:before="%d" w:after="120"/><w:outlineLvl w:val="%d"/></w:pPr><w:rPr><w:b/><w:sz w:val="%d"/></w:rPr></w:style>' + #13#10,
        [I, I, 400 - I * 40, I - 1, SIZES[I]]);
  Result := Result +
    '  <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' +
    '<w:pPr><w:spacing w:after="80"/></w:pPr><w:rPr><w:b/><w:sz w:val="44"/></w:rPr></w:style>' + #13#10 +
    '  <w:style w:type="paragraph" w:styleId="Caption"><w:name w:val="caption"/><w:basedOn w:val="Normal"/><w:qFormat/><w:rPr><w:color w:val="595959"/><w:sz w:val="19"/></w:rPr></w:style>' + #13#10 +
    '  <w:style w:type="paragraph" w:styleId="TOC1"><w:name w:val="toc 1"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="60"/></w:pPr></w:style>' + #13#10 +
    '  <w:style w:type="paragraph" w:styleId="TOC2"><w:name w:val="toc 2"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="60"/><w:ind w:left="240"/></w:pPr></w:style>' + #13#10 +
    '  <w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/><w:rPr><w:color w:val="595959"/><w:sz w:val="18"/></w:rPr></w:style>' + #13#10 +
    '</w:styles>';
end;

{ ja preenchido, com link; e um campo do Word, que a pessoa pode atualizar }
function TAIDOCXWriter.BuildContentsXML: string;
var I, N, Total: Integer;
begin
  Result := ''; Total := 0;
  for I := 0 to High(FElements) do if (FElements[I].ElementType = etHeading) and (FElements[I].Level <= 2) then Inc(Total);
  if (FContentsTitle = '') or (Total = 0) then Exit;
  Result := '    <w:p><w:pPr><w:spacing w:before="240"/></w:pPr>' + RunXML(FContentsTitle, '<w:b/><w:sz w:val="26"/>') + '</w:p>' + #13#10;
  N := 0;
  for I := 0 to High(FElements) do
  begin
    if (FElements[I].ElementType <> etHeading) or (FElements[I].Level > 2) then Continue;
    Inc(N);
    Result := Result + Format('    <w:p><w:pPr><w:pStyle w:val="TOC%d"/></w:pPr>', [FElements[I].Level]);
    if N = 1 then
      Result := Result + '<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> TOC \o "1-2" \h \z \u </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r>';
    Result := Result + Format('<w:hyperlink w:anchor="_Toc%d" w:history="1">', [I + 1]) + RunXML(FElements[I].Text, '') + '</w:hyperlink>';
    if N = Total then Result := Result + '<w:r><w:fldChar w:fldCharType="end"/></w:r>';
    Result := Result + '</w:p>' + #13#10;
  end;
end;

function TAIDOCXWriter.BuildFooterXML: string;
begin
  Result := XML_HEAD + '<w:ftr ' + NS + '><w:p><w:pPr><w:pStyle w:val="Footer"/>' +
    Format('<w:tabs><w:tab w:val="right" w:pos="%d"/></w:tabs></w:pPr>', [PAGE_TEXT]);
  if FFooterText <> '' then Result := Result + RunXML(FFooterText, '');
  if FPageNumbers then
    Result := Result + '<w:r><w:tab/></w:r><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>' +
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>';
  Result := Result + '</w:p></w:ftr>';
end;

function TAIDOCXWriter.BuildDocumentXML: string;
const
  { com tipo: num "for in" direto, o FPC 3.2.2 corta os textos no tamanho do primeiro }
  SIDES: array[0..5] of string = ('top', 'left', 'bottom', 'right', 'insideH', 'insideV');
var
  I, R, C, RowsCount, Total: Integer;
  El: TAIDOCXElement;
  CellVal: string;
  Out_: TStringList;
  Wd: array of Integer;
  HasTitle: Boolean;

  procedure Row(const AValues: array of string; AFirst: Integer; AHead: Boolean);
  var K: Integer; Props: string;
  begin
    if AHead then Out_.Add('      <w:tr><w:trPr><w:cantSplit/><w:tblHeader/></w:trPr>')
    else Out_.Add('      <w:tr><w:trPr><w:cantSplit/></w:trPr>');
    if AHead then Props := '<w:b/>' else Props := '';
    for K := 0 to El.Cols - 1 do
    begin
      CellVal := '';
      if AFirst + K <= High(AValues) then CellVal := AValues[AFirst + K];
      Out_.Add(Format('        <w:tc><w:tcPr><w:tcW w:w="%d" w:type="dxa"/>', [Wd[K]]) + BoolToStr(AHead, '<w:shd w:val="clear" w:color="auto" w:fill="EEF2F7"/>', '') +
        '</w:tcPr><w:p><w:pPr><w:spacing w:before="40" w:after="40"/></w:pPr>' + RunXML(CellVal, Props) + '</w:p></w:tc>');
    end;
    Out_.Add('      </w:tr>');
  end;

begin
  Out_ := TStringList.Create;
  try
    Out_.LineBreak := #13#10;
    Out_.Add('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    Out_.Add('<w:document ' + NS + '>');
    Out_.Add('  <w:body>');
    HasTitle := (Length(FElements) > 0) and (FElements[0].ElementType = etTitle);
    if not HasTitle and (FContentsTitle <> '') then Out_.Add(BuildContentsXML);
    for I := 0 to High(FElements) do
    begin
      El := FElements[I];
      case El.ElementType of
        etTitle: Out_.Add('    <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr>' + RunXML(El.Text, '') + '</w:p>');
        etHeading:
          begin
            { o sumario do documento com titulo vem antes do primeiro capitulo }
            if HasTitle and (FContentsTitle <> '') then begin Out_.Add(BuildContentsXML); HasTitle := False; end;
            Out_.Add(Format('    <w:p><w:pPr><w:pStyle w:val="Heading%d"/></w:pPr><w:bookmarkStart w:id="%d" w:name="_Toc%1:d"/>', [El.Level, I + 1]) +
              RunXML(El.Text, '') + Format('<w:bookmarkEnd w:id="%d"/></w:p>', [I + 1]));
          end;
        etParagraph: Out_.Add('    <w:p>' + RunXML(El.Text, '') + '</w:p>');
        etCaption: Out_.Add('    <w:p><w:pPr><w:pStyle w:val="Caption"/></w:pPr>' + RunXML(El.Text, '') + '</w:p>');
        etPageBreak: Out_.Add('    <w:p><w:r><w:br w:type="page"/></w:r></w:p>');
        etImage:
          Out_.Add(Format('    <w:p><w:pPr><w:keepNext/></w:pPr><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="%d" cy="%d"/>' +
            '<wp:docPr id="%d" name="%s"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic>' +
            '<pic:nvPicPr><pic:cNvPr id="%2:d" name="%3:s"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rImg%4:d"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>' +
            '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="%0:d" cy="%1:d"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>' +
            '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>', [El.WidthEMU, El.HeightEMU, El.Image + 1, XMLEncode(El.Text), El.Image + 1]));
        etTable:
          begin
            Wd := nil; SetLength(Wd, El.Cols); Total := 0;
            for C := 0 to El.Cols - 1 do
            begin
              Wd[C] := 1;
              if (C <= High(El.Widths)) and (El.Widths[C] > 0) then Wd[C] := El.Widths[C];
              Inc(Total, Wd[C]);
            end;
            for C := 0 to El.Cols - 1 do Wd[C] := Int64(PAGE_TEXT) * Wd[C] div Total;
            Out_.Add('    <w:tbl><w:tblPr><w:tblW w:w="' + IntToStr(PAGE_TEXT) + '" w:type="dxa"/><w:tblBorders>');
            for CellVal in SIDES do
              Out_.Add('<w:' + CellVal + ' w:val="single" w:sz="4" w:space="0" w:color="BFC7D1"/>');
            Out_.Add('</w:tblBorders><w:tblLayout w:type="fixed"/><w:tblCellMar><w:left w:w="100" w:type="dxa"/><w:right w:w="100" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid>');
            for C := 0 to El.Cols - 1 do Out_.Add(Format('<w:gridCol w:w="%d"/>', [Wd[C]]));
            Out_.Add('</w:tblGrid>');
            if Length(El.Headers) > 0 then Row(El.Headers, 0, True);
            RowsCount := (Length(El.Rows) + El.Cols - 1) div El.Cols;
            for R := 0 to RowsCount - 1 do Row(El.Rows, R * El.Cols, False);
            { tabela sem nenhuma linha nao e aceita }
            if (Length(El.Headers) = 0) and (RowsCount = 0) then Row([], 0, False);
            Out_.Add('    </w:tbl>');
            { o Word exige um paragrafo entre tabelas e no fim }
            Out_.Add('    <w:p><w:pPr><w:spacing w:after="60" w:line="120" w:lineRule="exact"/></w:pPr></w:p>');
          end;
      end;
    end;
    Out_.Add('    <w:sectPr>');
    if FPageNumbers or (FFooterText <> '') then Out_.Add('<w:footerReference w:type="default" r:id="rId2"/>');
    Out_.Add('<w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>');
    Out_.Add('  </w:body>');
    Out_.Add('</w:document>');
    Result := Out_.Text;
  finally
    Out_.Free;
  end;
end;

procedure TAIDOCXWriter.SaveToStream(AStream: TStream);
var Zip: TZipper; Parts: TFPList; I: Integer;

  procedure Part(const AName, AText: string);
  var S: TStringStream;
  begin
    S := TStringStream.Create(AText);
    Parts.Add(S);
    Zip.Entries.AddFileEntry(S, AName);
  end;

begin
  Zip := TZipper.Create;
  Parts := TFPList.Create;
  try
    Part('[Content_Types].xml', BuildContentTypesXML);
    Part('_rels/.rels', BuildRelsXML);
    Part('word/_rels/document.xml.rels', BuildWordRelsXML);
    Part('docProps/core.xml', BuildCoreXML);
    Part('word/styles.xml', BuildStylesXML);
    if FPageNumbers or (FFooterText <> '') then Part('word/footer1.xml', BuildFooterXML);
    Part('word/document.xml', BuildDocumentXML);
    for I := 0 to High(FImages) do
    begin
      FImages[I].Data.Position := 0;
      Zip.Entries.AddFileEntry(FImages[I].Data, Format('word/media/image%d.%s', [I + 1, FImages[I].Ext]));
    end;
    Zip.SaveToStream(AStream);
  finally
    Zip.Free;
    for I := 0 to Parts.Count - 1 do TObject(Parts[I]).Free;
    Parts.Free;
  end;
end;

function TAIDOCXWriter.SaveToFile(const AFileName: string): Boolean;
var M: TMemoryStream;
begin
  Result := False; FLastError := '';
  if Trim(AFileName) = '' then Exit;
  M := TMemoryStream.Create;
  try
    try
      SaveToStream(M);
      M.SaveToFile(AFileName);
      Result := True;
    except
      on E: Exception do FLastError := E.Message;
    end;
  finally
    M.Free;
  end;
end;

end.
