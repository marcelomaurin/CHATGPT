unit aidocview;

{ Lazarus AI Suite - AI Project
  TAIDocView: leitura de um documento em capitulos (aidocversions), desenhado no
  Canvas como uma folha branca.

  - Folha no centro, no maximo 800 px; o indice dos capitulos fica ao lado
    quando cabe e segue a leitura.
  - Cada paragrafo, imagem e linha de tabela e um trecho. Com o mouse em cima ou
    o foco do teclado, aparecem as acoes: de onde veio e falar sobre ele.
  - Trecho marcado (AIDocCompare): o que entrou em fundo verde com +, o que saiu
    riscado com -. Cor nunca e o unico sinal.
  - Cada capitulo pode ter um aviso ("Escrevendo", "Nao consegui") com um botao.
  - Teclado: setas andam pelos trechos, PgUp, PgDn, Home e End rolam, Enter fala
    sobre o trecho, Shift+Enter mostra a origem, Ctrl+C copia.
  - Criada por codigo; ainda nao esta na paleta.
  - So le: quem muda o documento e quem o montou. So o que aparece e desenhado. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Types, Contnrs, Controls, Graphics, Forms, StdCtrls, Clipbrd, LCLType, LCLIntf, LResources, aidocversions;

type
  TAIDocPictureEvent = procedure(Sender: TObject; const ABlock: TAIDocBlock; out APicture: TGraphic) of object;
  TAIDocPieceEvent = procedure(Sender: TObject; APiece: Integer) of object;
  TAIDocChapterEvent = procedure(Sender: TObject; const AChapter: string) of object;

  TAIDocView = class(TCustomControl)
  private type
    TFace = (dfText, dfBold, dfTitle, dfChapter, dfSmall, dfIndex);
    TRun = record
      X, Y: Integer;                 // dentro do trecho
      Text: string;
      Face: TFace;
      Muted: Boolean;
    end;
    TPiece = record
      Chapter, Block, Row: Integer;  // Block -1: titulo do capitulo ou aviso; Row -1: o bloco inteiro
      Ref, Plain: string;
      Mark: TAIDocMark;
      Runs: array of TRun;
      Rules: array of Integer;       // riscos horizontais
      Picture: TGraphic;             // do dono
      PicRect: TRect;
      Note: Boolean;
      Button, Button2: TRect;        // do aviso
      ButtonText, ButtonText2: string;
      Top, Height: Integer;
    end;
    TNote = record Text, Button, Button2: string; end;
  private
    FChapters: TAIDocChapters;
    FTitle, FSubtitle: string;
    FNotes: array of TNote;
    FPieces: array of TPiece;
    FBar: TScrollBar;
    FMeasure: TBitmap;
    FWidths: TFPHashList;
    FScalePct, FScrollY, FTotal, FHot, FFocus, FHotIndex, FHotPart: Integer;
    FSettingBar: Boolean;
    FTalkText, FOriginText: string;
    FColorBackground, FColorPage, FColorBorder, FColorText, FColorMuted, FColorLink, FColorHot, FColorAdded, FColorRemoved: TColor;
    FOnPicture: TAIDocPictureEvent;
    FOnTalk, FOnOrigin: TAIDocPieceEvent;
    FOnNote, FOnNote2: TAIDocChapterEvent;
    function P(N: Integer): Integer;
    procedure Face(C: TCanvas; AFace: TFace);
    function TextW(const S: string; AFace: TFace): Integer;
    function LineH(AFace: TFace): Integer;
    procedure Wrap(var APiece: TPiece; const S: string; AFace: TFace; AMuted: Boolean; AX, AWidth: Integer; var Y: Integer);
    procedure Build;
    function IndexWidth: Integer;
    function PageRect: TRect;
    function Inner: TRect;
    function IndexRect(I: Integer): TRect;
    function ActionRect(APiece, APart: Integer): TRect;
    procedure SetScalePct(AValue: Integer);
    procedure SetScrollY(AValue: Integer);
    procedure BarChange(Sender: TObject);
    function PieceAt(X, Y: Integer): Integer;
    procedure PaintPiece(I: Integer);
    procedure MoveFocus(ADelta: Integer);
    procedure Act(APiece, APart: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { troca o documento; a leitura continua no mesmo capitulo }
    procedure SetDoc(const AChapters: TAIDocChapters; const ATitle, ASubtitle: string);
    { aviso no comeco do capitulo; AButton2 e a outra saida, so com AButton }
    procedure SetNote(const AChapter, AText: string; const AButton: string = ''; const AButton2: string = '');
    procedure ClearNotes;
    function NoteText(const AChapter: string): string;
    procedure PressNote(const AChapter: string; ASecond: Boolean = False);
    procedure ScrollToChapter(const AChapter: string);
    procedure ScrollToTop;
    function CurrentChapter: Integer;
    function PieceCount: Integer;
    { capitulo, texto e origem de um trecho }
    function PieceChapter(I: Integer): string;
    function PieceText(I: Integer): string;
    function PieceRef(I: Integer): string;
    function PieceMark(I: Integer): TAIDocMark;
    function PieceRect(I: Integer): TRect;
    procedure PressTalk(I: Integer);
    procedure PressOrigin(I: Integer);
    procedure FocusPiece(I: Integer);
    { mede de novo e pede as imagens outra vez }
    procedure Relayout;
    property FocusedPiece: Integer read FFocus;
    property IndexVisibleWidth: Integer read IndexWidth;
    property ScrollY: Integer read FScrollY write SetScrollY;
    property ContentHeight: Integer read FTotal;
  published
    property Align;
    property Anchors;
    property Font;
    property ParentFont;
    property TabStop default True;
    property ScalePct: Integer read FScalePct write SetScalePct default 100;
    property TalkText: string read FTalkText write FTalkText;
    property OriginText: string read FOriginText write FOriginText;
    property ColorBackground: TColor read FColorBackground write FColorBackground;
    property ColorPage: TColor read FColorPage write FColorPage;
    property ColorBorder: TColor read FColorBorder write FColorBorder;
    property ColorText: TColor read FColorText write FColorText;
    property ColorMuted: TColor read FColorMuted write FColorMuted;
    property ColorLink: TColor read FColorLink write FColorLink;
    property OnPicture: TAIDocPictureEvent read FOnPicture write FOnPicture;
    property OnTalk: TAIDocPieceEvent read FOnTalk write FOnTalk;
    property OnOrigin: TAIDocPieceEvent read FOnOrigin write FOnOrigin;
    property OnNote: TAIDocChapterEvent read FOnNote write FOnNote;
    property OnNote2: TAIDocChapterEvent read FOnNote2 write FOnNote2;
  end;

implementation

constructor TAIDocView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  SetInitialBounds(0, 0, 640, 480);
  TabStop := True; DoubleBuffered := True;
  FScalePct := 100; FHot := -1; FFocus := -1; FHotIndex := -1; FHotPart := -1;
  FTalkText := 'Falar sobre isto'; FOriginText := 'Ver na conversa';
  FColorBackground := RGBToColor(244, 246, 250); FColorPage := clWhite; FColorBorder := RGBToColor(226, 232, 240);
  FColorText := RGBToColor(15, 23, 42); FColorMuted := RGBToColor(100, 116, 139); FColorLink := RGBToColor(37, 99, 235);
  FColorHot := RGBToColor(241, 245, 251); FColorAdded := RGBToColor(220, 252, 231); FColorRemoved := RGBToColor(254, 226, 226);
  FMeasure := TBitmap.Create; FMeasure.SetSize(4, 4);
  FWidths := TFPHashList.Create;
  FBar := TScrollBar.Create(Self);
  FBar.Parent := Self; FBar.Kind := sbVertical; FBar.Align := alRight; FBar.TabStop := False; FBar.Visible := False;
  FBar.OnChange := @BarChange;
end;

destructor TAIDocView.Destroy;
begin
  FreeAndNil(FWidths); FMeasure.Free;
  inherited Destroy;
end;

function TAIDocView.P(N: Integer): Integer;
begin
  Result := MulDiv(N, FScalePct, 100);
end;

procedure TAIDocView.SetScalePct(AValue: Integer);
begin
  if (AValue < 50) or (AValue = FScalePct) then Exit;
  FScalePct := AValue; FWidths.Clear; Build;
end;

procedure TAIDocView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  if FWidths = nil then Exit;
  FWidths.Clear; Build;
end;

procedure TAIDocView.Face(C: TCanvas; AFace: TFace);
var S: Integer;
begin
  C.Font.Assign(Font);
  S := C.Font.Size;
  if S <= 0 then S := 11;
  C.Font.Style := [];
  case AFace of
    dfBold: C.Font.Style := [fsBold];
    dfTitle: begin C.Font.Size := S + 7; C.Font.Style := [fsBold]; Exit; end;
    dfChapter: begin C.Font.Size := S + 2; C.Font.Style := [fsBold]; Exit; end;
    dfSmall, dfIndex: begin C.Font.Size := Max(8, S - 2); Exit; end;
    else ;
  end;
  C.Font.Size := S;
end;

function TAIDocView.TextW(const S: string; AFace: TFace): Integer;
var Key: ShortString; V: PtrInt;
begin
  if S = '' then Exit(0);
  Key := Chr(48 + Ord(AFace)) + S;
  if Length(S) < 250 then
  begin
    V := PtrInt(FWidths.Find(Key));
    if V > 0 then Exit(V - 1);
  end;
  Face(FMeasure.Canvas, AFace);
  Result := FMeasure.Canvas.TextWidth(S);
  if Length(S) < 250 then FWidths.Add(Key, Pointer(PtrInt(Result + 1)));
end;

function TAIDocView.LineH(AFace: TFace): Integer;
begin
  Face(FMeasure.Canvas, AFace);
  Result := FMeasure.Canvas.TextHeight('Ágj') + P(5);
end;

{ quebra em palavras; ideograma quebra em qualquer letra, e palavra maior que a
  linha e cortada em caracteres inteiros }
procedure TAIDocView.Wrap(var APiece: TPiece; const S: string; AFace: TFace; AMuted: Boolean; AX, AWidth: Integer; var Y: Integer);
var I, N, H: Integer; Line, W: string;

  function CharLen(K: Integer): Integer;
  begin
    case S[K] of
      #$C0..#$DF: Result := 2;
      #$E0..#$EF: Result := 3;
      #$F0..#$F7: Result := 4;
      else Result := 1;
    end;
    Result := Min(Result, Length(S) - K + 1);
  end;

  procedure Flush;
  begin
    if Line <> '' then
    begin
      SetLength(APiece.Runs, Length(APiece.Runs) + 1);
      with APiece.Runs[High(APiece.Runs)] do begin X := AX; Text := TrimRight(Line); Muted := AMuted; Face := AFace; end;
      APiece.Runs[High(APiece.Runs)].Y := Y;
    end;
    Line := ''; Inc(Y, H);
  end;

  procedure Put(const T: string);
  var K, L: Integer; Part: string;
  begin
    if T = '' then Exit;
    if (Line <> '') and (TextW(Line + T, AFace) > AWidth) then Flush;
    if TextW(T, AFace) <= AWidth then begin Line := Line + T; Exit; end;
    K := 1;
    while K <= Length(T) do
    begin
      L := 1;
      while (K + L <= Length(T)) and (Ord(T[K + L]) and $C0 = $80) do Inc(L);
      Part := Copy(T, K, L);
      if (Line <> '') and (TextW(Line + Part, AFace) > AWidth) then Flush;
      Line := Line + Part; Inc(K, L);
    end;
  end;

begin
  Line := ''; W := ''; H := LineH(AFace); I := 1;
  while I <= Length(S) do
  begin
    N := CharLen(I);
    if S[I] = #10 then begin Put(W); W := ''; Flush; end
    else if S[I] = ' ' then
    begin
      Put(W); W := '';
      if (Line <> '') and (TextW(Line + ' ', AFace) <= AWidth) then Line := Line + ' ';
    end
    else if S[I] in [#$E3..#$E9] then begin Put(W); W := ''; Put(Copy(S, I, N)); end
    else if S[I] <> #13 then W := W + Copy(S, I, N);
    Inc(I, N);
  end;
  Put(W);
  if (Line <> '') or (S = '') then Flush;
end;

function TAIDocView.IndexWidth: Integer;
begin
  Result := 0;
  if (Length(FChapters) > 0) and (ClientWidth - FBar.Width >= P(860)) then Result := P(210);
end;

function TAIDocView.PageRect: TRect;
var W, X: Integer;
begin
  W := Max(P(200), Min(P(800), ClientWidth - FBar.Width - IndexWidth - P(32)));
  X := IndexWidth + Max(P(16), (ClientWidth - FBar.Width - IndexWidth - W) div 2);
  Result := Rect(X, P(16) - FScrollY, X + W, P(16) - FScrollY + FTotal);
end;

function TAIDocView.Inner: TRect;
var M: Integer;
begin
  Result := PageRect;
  if Result.Right - Result.Left < P(480) then M := P(18) else M := P(44);
  Inc(Result.Left, M); Dec(Result.Right, M);
end;

procedure TAIDocView.Build;
var C, B, R, Y, W, Keep: Integer; X: TPiece; Cols: array of Integer; KeepOff: Integer;

  procedure Start(AChapter, ABlock, ARow: Integer; const APlain: string);
  begin
    X := Default(TPiece);
    X.Chapter := AChapter; X.Block := ABlock; X.Row := ARow; X.Plain := APlain; X.Top := Y;
  end;
  procedure Done(AHeight, AGap: Integer);
  begin
    X.Height := AHeight; Inc(Y, AHeight + AGap);
    SetLength(FPieces, Length(FPieces) + 1); FPieces[High(FPieces)] := X;
  end;

  procedure Columns(const K: TAIDocBlock);
  var Want, Load: array of Integer; I, N, Sum, Left_, Free_, Open_, Base, Total: Integer; L: TStringList; S: string;
  begin
    L := TStringList.Create;
    try
      L.StrictDelimiter := True; L.Delimiter := #9; L.QuoteChar := #0; Want := nil; Load := nil;
      for S in K.Rows do
      begin
        L.DelimitedText := S;
        if L.Count > Length(Want) then begin SetLength(Want, L.Count); SetLength(Load, L.Count); end;
        for I := 0 to L.Count - 1 do
        begin
          N := TextW(L[I], dfBold) + P(18); Want[I] := Max(Want[I], Min(W, N)); Inc(Load[I], Min(20 * W, N));
        end;
      end;
    finally L.Free; end;
    N := Length(Want);
    SetLength(Cols, N);
    if N = 0 then Exit;
    Sum := 0;
    for I := 0 to N - 1 do Inc(Sum, Want[I]);
    { a coluna curta fica com o que precisa; as compridas dividem o resto: metade
      em partes iguais e metade conforme o texto que cada uma tem }
    Left_ := W; Open_ := N;
    for I := 0 to N - 1 do Cols[I] := 0;
    if Sum <= W then begin for I := 0 to N - 1 do Cols[I] := Want[I]; Cols[N - 1] := Cols[N - 1] + W - Sum; Exit; end;
    repeat
      Free_ := 0; Sum := Left_ div Open_;
      for I := 0 to N - 1 do
        if (Cols[I] = 0) and (Want[I] <= Sum) then
        begin Cols[I] := Max(1, Want[I]); Dec(Left_, Cols[I]); Dec(Open_); Inc(Free_); end;
    until (Free_ = 0) or (Open_ = 0);
    if Open_ = 0 then Exit;
    Base := Left_ div (2 * Open_); Total := 0;
    for I := 0 to N - 1 do if Cols[I] = 0 then Inc(Total, Load[I]);
    for I := 0 to N - 1 do if Cols[I] = 0 then Cols[I] := Base + Round((Left_ - Base * Open_) * (Load[I] / Max(1, Total)));
  end;

  procedure Table(const K: TAIDocBlock);
  var L: TStringList; I, R, CX, CY, Bottom: Integer; Fc: TFace;
  begin
    if K.Text <> '' then begin Start(C, B, -1, K.Text); CY := P(2); Wrap(X, K.Text, dfBold, False, 0, W, CY); Done(CY, P(2)); end;
    Columns(K);
    L := TStringList.Create;
    try
      L.StrictDelimiter := True; L.Delimiter := #9; L.QuoteChar := #0;
      for R := 0 to High(K.Rows) do
      begin
        L.DelimitedText := K.Rows[R];
        Start(C, B, R, StringReplace(K.Rows[R], #9, ' | ', [rfReplaceAll]));
        X.Mark := K.Mark;
        if R <= High(K.RowMarks) then X.Mark := K.RowMarks[R];
        if R <= High(K.Refs) then X.Ref := K.Refs[R];
        if R = 0 then Fc := dfSmall else Fc := dfText;
        CX := 0; Bottom := 0;
        for I := 0 to L.Count - 1 do
        begin
          CY := P(7);
          Wrap(X, L[I], Fc, R = 0, CX, Cols[I] - P(14), CY);
          Bottom := Max(Bottom, CY); Inc(CX, Cols[I]);
        end;
        X.Rules := [Bottom + P(5)];
        Done(Bottom + P(6), 0);
      end;
    finally L.Free; end;
    Inc(Y, P(12));
  end;

  procedure Picture(const K: TAIDocBlock);
  var CY, PW, PH: Integer; F: Double;
  begin
    Start(C, B, -1, K.Text); X.Mark := K.Mark;
    if Length(K.Refs) > 0 then X.Ref := K.Refs[0];
    if Assigned(FOnPicture) then FOnPicture(Self, K, X.Picture);
    CY := P(4);
    if (X.Picture <> nil) and (X.Picture.Width > 0) and (X.Picture.Height > 0) then
    begin
      F := Min(1.0, Min(W / X.Picture.Width, P(320) / X.Picture.Height));
      PW := Round(X.Picture.Width * F); PH := Round(X.Picture.Height * F);
      X.PicRect := Rect(0, CY, PW, CY + PH); Inc(CY, PH + P(6));
    end;
    Wrap(X, K.Text, dfSmall, True, 0, W, CY);
    Done(CY + P(4), P(10));
  end;

  procedure Note(const N: TNote);
  var CY, BW, BX: Integer;
  begin
    if N.Text = '' then Exit;
    Start(C, -1, -1, N.Text); X.Note := True;
    CY := P(8); Wrap(X, N.Text, dfText, True, P(12), W - P(24), CY);
    if N.Button <> '' then
    begin
      BW := TextW(N.Button, dfBold) + P(28);
      X.ButtonText := N.Button; X.Button := Rect(P(12), CY + P(4), P(12) + BW, CY + P(36));
      if N.Button2 <> '' then
      begin
        BX := P(20) + BW; BW := TextW(N.Button2, dfBold) + P(28);
        if BX + BW > W then begin BX := P(12); Inc(CY, P(42)); end;
        X.ButtonText2 := N.Button2; X.Button2 := Rect(BX, CY + P(4), BX + BW, CY + P(36));
      end;
      Inc(CY, P(42));
    end;
    Done(CY + P(8), P(10));
  end;

begin
  if not HandleAllocated and (ClientWidth < 20) then Exit;
  Keep := CurrentChapter; KeepOff := 0;
  if Keep >= 0 then
    for C := 0 to High(FPieces) do
      if (FPieces[C].Chapter = Keep) and (FPieces[C].Block < 0) then begin KeepOff := FScrollY - FPieces[C].Top; Break; end;
  FPieces := nil; FHot := -1;
  W := Inner.Right - Inner.Left;
  Y := P(30);
  Start(-1, -1, -1, FTitle);
  R := 0;
  if FSubtitle <> '' then Wrap(X, FSubtitle, dfSmall, True, 0, W, R);
  Wrap(X, FTitle, dfTitle, False, 0, W, R);
  Done(R, P(10));
  for C := 0 to High(FChapters) do
  begin
    Start(C, -1, -1, FChapters[C].Title);
    R := P(14); Wrap(X, FChapters[C].Title, dfChapter, False, 0, W, R); Done(R, P(4));
    Note(FNotes[C]);
    for B := 0 to High(FChapters[C].Blocks) do
      case FChapters[C].Blocks[B].Kind of
        adbText:
          begin
            Start(C, B, -1, FChapters[C].Blocks[B].Text); X.Mark := FChapters[C].Blocks[B].Mark;
            if Length(FChapters[C].Blocks[B].Refs) > 0 then X.Ref := FChapters[C].Blocks[B].Refs[0];
            R := P(4); Wrap(X, X.Plain, dfText, False, 0, W, R); Done(R + P(4), P(4));
          end;
        adbTable: Table(FChapters[C].Blocks[B]);
        adbImage: Picture(FChapters[C].Blocks[B]);
      end;
  end;
  FTotal := Y + P(30);
  if FFocus > High(FPieces) then FFocus := -1;
  if (Keep > 0) and (Keep <= High(FChapters)) then
    for C := 0 to High(FPieces) do
      if (FPieces[C].Chapter = Keep) and (FPieces[C].Block < 0) then begin FScrollY := FPieces[C].Top + KeepOff; Break; end;
  SetScrollY(FScrollY);
end;

procedure TAIDocView.SetScrollY(AValue: Integer);
var M, H: Integer;
begin
  H := FTotal + P(32);
  M := Max(0, H - ClientHeight);
  AValue := EnsureRange(AValue, 0, M);
  FSettingBar := True;
  try
    FBar.Visible := M > 0;
    if M > 0 then
    begin
      FBar.SetParams(AValue, 0, Max(1, H), Max(1, ClientHeight));
      FBar.SmallChange := P(40); FBar.LargeChange := Max(1, ClientHeight - P(40));
    end;
  finally FSettingBar := False; end;
  FScrollY := AValue;
  Invalidate;
end;

procedure TAIDocView.BarChange(Sender: TObject);
begin
  if not FSettingBar then SetScrollY(FBar.Position);
end;

procedure TAIDocView.Resize;
begin
  inherited Resize;
  if FWidths <> nil then Build;
end;

procedure TAIDocView.Relayout;
begin
  Build;
end;

procedure TAIDocView.SetDoc(const AChapters: TAIDocChapters; const ATitle, ASubtitle: string);
var Old: array of TNote; Ids: TAIDocStrings; I, K: Integer;
begin
  Old := nil; Ids := nil;
  SetLength(Old, Length(FNotes)); SetLength(Ids, Length(FNotes));
  for I := 0 to High(FNotes) do begin Old[I] := FNotes[I]; Ids[I] := FChapters[I].Id; end;
  FChapters := AChapters; FTitle := ATitle; FSubtitle := ASubtitle;
  FNotes := nil; SetLength(FNotes, Length(FChapters));
  for I := 0 to High(FChapters) do
    for K := 0 to High(Ids) do if SameText(Ids[K], FChapters[I].Id) then FNotes[I] := Old[K];
  Build;
end;

procedure TAIDocView.SetNote(const AChapter, AText: string; const AButton, AButton2: string);
var I: Integer;
begin
  I := AIDocChapterIndex(FChapters, AChapter);
  if (I < 0) or ((FNotes[I].Text = AText) and (FNotes[I].Button = AButton) and (FNotes[I].Button2 = AButton2)) then Exit;
  FNotes[I].Text := AText; FNotes[I].Button := AButton; FNotes[I].Button2 := AButton2;
  Build;
end;

procedure TAIDocView.ClearNotes;
var I: Integer;
begin
  for I := 0 to High(FNotes) do FNotes[I] := Default(TNote);
  Build;
end;

function TAIDocView.NoteText(const AChapter: string): string;
var I: Integer;
begin
  I := AIDocChapterIndex(FChapters, AChapter);
  if I < 0 then Result := '' else Result := FNotes[I].Text;
end;

procedure TAIDocView.PressNote(const AChapter: string; ASecond: Boolean);
begin
  if ASecond then begin if Assigned(FOnNote2) then FOnNote2(Self, AChapter); Exit; end;
  if Assigned(FOnNote) then FOnNote(Self, AChapter);
end;

procedure TAIDocView.ScrollToChapter(const AChapter: string);
var I, C: Integer;
begin
  C := AIDocChapterIndex(FChapters, AChapter);
  for I := 0 to High(FPieces) do
    if (FPieces[I].Chapter = C) and (C >= 0) then begin SetScrollY(FPieces[I].Top); Exit; end;
end;

procedure TAIDocView.ScrollToTop;
begin
  SetScrollY(0);
end;

function TAIDocView.CurrentChapter: Integer;
var I: Integer;
begin
  Result := -1;
  for I := 0 to High(FPieces) do
    if FPieces[I].Top <= FScrollY + P(60) then Result := Max(Result, FPieces[I].Chapter);
  if (Result < 0) and (Length(FPieces) > 0) and (Length(FChapters) > 0) then Result := 0;
  { no fim da folha, o ultimo: um capitulo curto nunca chega ao alto }
  if (FScrollY > 0) and (FScrollY >= FTotal + P(32) - ClientHeight) then Result := High(FChapters);
end;

function TAIDocView.PieceCount: Integer;
begin
  Result := Length(FPieces);
end;

function TAIDocView.PieceChapter(I: Integer): string;
begin
  if FPieces[I].Chapter < 0 then Result := '' else Result := FChapters[FPieces[I].Chapter].Id;
end;

function TAIDocView.PieceText(I: Integer): string;
begin
  Result := FPieces[I].Plain;
end;

function TAIDocView.PieceRef(I: Integer): string;
begin
  Result := FPieces[I].Ref;
end;

function TAIDocView.PieceMark(I: Integer): TAIDocMark;
begin
  Result := FPieces[I].Mark;
end;

function TAIDocView.PieceRect(I: Integer): TRect;
var R: TRect;
begin
  R := Inner;
  Result := Rect(R.Left, R.Top + FPieces[I].Top, R.Right, R.Top + FPieces[I].Top + FPieces[I].Height);
end;

{ titulo, aviso e cabecalho de tabela nao tem acao }
function Active(ABlock, ARow: Integer): Boolean;
begin
  Result := (ABlock >= 0) and (ARow <> 0);
end;

procedure TAIDocView.Act(APiece, APart: Integer);
begin
  if (APiece < 0) or (APiece > High(FPieces)) or not Active(FPieces[APiece].Block, FPieces[APiece].Row) then Exit;
  if APart = 0 then begin if Assigned(FOnTalk) then FOnTalk(Self, APiece); end
  else if (FPieces[APiece].Ref <> '') and Assigned(FOnOrigin) then FOnOrigin(Self, APiece);
end;

procedure TAIDocView.PressTalk(I: Integer);
begin
  Act(I, 0);
end;

procedure TAIDocView.PressOrigin(I: Integer);
begin
  Act(I, 1);
end;

procedure TAIDocView.FocusPiece(I: Integer);
var R: TRect;
begin
  if (I < 0) or (I > High(FPieces)) then Exit;
  FFocus := I; R := PieceRect(I);
  if R.Bottom > ClientHeight - P(8) then SetScrollY(FScrollY + Min(R.Bottom - ClientHeight + P(12), R.Top - P(12)))
  else if R.Top < P(8) then SetScrollY(FScrollY + R.Top - P(12));
  Invalidate;
end;

procedure TAIDocView.MoveFocus(ADelta: Integer);
var I: Integer;
begin
  I := FFocus;
  if I < 0 then
  begin
    { comeca pelo que esta na tela }
    I := 0;
    while (I < High(FPieces)) and (PieceRect(I).Bottom < P(8)) do Inc(I);
    Dec(I, ADelta);
  end;
  repeat Inc(I, ADelta) until (I < 0) or (I > High(FPieces)) or Active(FPieces[I].Block, FPieces[I].Row);
  if (I >= 0) and (I <= High(FPieces)) then FocusPiece(I)
  else SetScrollY(FScrollY + ADelta * P(80));
end;

function TAIDocView.IndexRect(I: Integer): TRect;
begin
  Result := Rect(P(12), P(20) + I * P(30), IndexWidth - P(4), P(20) + (I + 1) * P(30));
end;

{ 0 = falar, 1 = origem; juntas no canto de baixo do trecho }
function TAIDocView.ActionRect(APiece, APart: Integer): TRect;
var R: TRect; W0, W1: Integer;
begin
  R := PieceRect(APiece);
  W0 := TextW(FTalkText, dfSmall) + P(18); W1 := TextW(FOriginText, dfSmall) + P(18);
  if APart = 0 then Result := Rect(R.Right - W0, R.Bottom - P(4), R.Right, R.Bottom + P(20))
  else if FPieces[APiece].Ref = '' then Result := Rect(0, 0, 0, 0)
  else Result := Rect(R.Right - W0 - W1, R.Bottom - P(4), R.Right - W0, R.Bottom + P(20));
end;

function TAIDocView.PieceAt(X, Y: Integer): Integer;
var R: TRect; I: Integer;
begin
  Result := -1;
  R := Inner;
  if (X < R.Left - P(12)) or (X > R.Right + P(12)) then Exit;
  { as acoes ficam por cima do trecho seguinte }
  if (FHot >= 0) and (FHot <= High(FPieces)) and (PtInRect(ActionRect(FHot, 0), Point(X, Y)) or PtInRect(ActionRect(FHot, 1), Point(X, Y))) then Exit(FHot);
  for I := 0 to High(FPieces) do
    if (Y >= R.Top + FPieces[I].Top) and (Y < R.Top + FPieces[I].Top + FPieces[I].Height) then Exit(I);
end;

{ ---------------- desenho ---------------- }

procedure TAIDocView.PaintPiece(I: Integer);
var R, B: TRect; K: Integer; S: string;
begin
  R := PieceRect(I);
  if (R.Bottom < 0) or (R.Top > ClientHeight) then Exit;
  with FPieces[I] do
  begin
    B := Rect(R.Left - P(10), R.Top, R.Right + P(10), R.Bottom);
    Canvas.Pen.Style := psClear; Canvas.Brush.Style := bsSolid;
    if Mark = admAdded then begin Canvas.Brush.Color := FColorAdded; Canvas.FillRect(B); end
    else if Mark = admRemoved then begin Canvas.Brush.Color := FColorRemoved; Canvas.FillRect(B); end
    else if Note then begin Canvas.Brush.Color := FColorHot; Canvas.FillRect(B); end
    else if ((I = FHot) or ((I = FFocus) and Focused)) and Active(Block, Row) then begin Canvas.Brush.Color := FColorHot; Canvas.FillRect(B); end;
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Style := bsClear;
    if Picture <> nil then
      Canvas.StretchDraw(Rect(R.Left + PicRect.Left, R.Top + PicRect.Top, R.Left + PicRect.Right, R.Top + PicRect.Bottom), Picture);
    for K := 0 to High(Runs) do
    begin
      Self.Face(Canvas, Runs[K].Face);
      if Runs[K].Muted then Canvas.Font.Color := FColorMuted else Canvas.Font.Color := FColorText;
      if Mark = admRemoved then Canvas.Font.Style := Canvas.Font.Style + [fsStrikeOut];
      Canvas.Brush.Style := bsClear;
      Canvas.TextOut(R.Left + Runs[K].X, R.Top + Runs[K].Y, Runs[K].Text);
    end;
    if Mark <> admSame then
    begin
      if Mark = admAdded then S := '+' else S := '−';
      Self.Face(Canvas, dfBold); Canvas.Font.Color := FColorText; Canvas.Brush.Style := bsClear;
      Canvas.TextOut(R.Left - P(24), R.Top + P(4), S);
    end;
    Canvas.Pen.Color := FColorBorder;
    for K := 0 to High(Rules) do Canvas.Line(R.Left, R.Top + Rules[K], R.Right, R.Top + Rules[K]);
    for K := 0 to 1 do
    begin
      if K = 0 then begin B := Button; S := ButtonText; end else begin B := Button2; S := ButtonText2; end;
      if S = '' then Continue;
      Types.OffsetRect(B, R.Left, R.Top);
      Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorPage; Canvas.Pen.Color := FColorLink;
      Canvas.RoundRect(B, P(8), P(8));
      Self.Face(Canvas, dfBold); Canvas.Font.Color := FColorLink; Canvas.Brush.Style := bsClear;
      Canvas.TextOut(B.Left + P(14), B.Top + (B.Bottom - B.Top - Canvas.TextHeight('Ág')) div 2, S);
    end;
    if (I = FFocus) and Focused and Active(Block, Row) then
    begin
      Canvas.Brush.Style := bsClear; Canvas.Pen.Color := FColorLink;
      Canvas.Rectangle(R.Left - P(10), R.Top, R.Right + P(10), R.Bottom);
    end;
  end;
end;

procedure TAIDocView.Paint;
var R, A: TRect; I, K, Cur, Who: Integer; S: string;
begin
  Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorBackground; Canvas.FillRect(ClientRect);
  if Length(FPieces) = 0 then Exit;
  R := PageRect;
  Canvas.Pen.Style := psSolid; Canvas.Pen.Color := FColorBorder; Canvas.Brush.Color := FColorPage;
  Canvas.Rectangle(R.Left, Max(-2, R.Top), R.Right, Min(ClientHeight + 2, R.Bottom));
  for I := 0 to High(FPieces) do PaintPiece(I);
  { as acoes por cima de tudo }
  Who := FHot;
  if (Who < 0) and Focused then Who := FFocus;
  if (Who >= 0) and Active(FPieces[Who].Block, FPieces[Who].Row) then
    for K := 0 to 1 do
    begin
      A := ActionRect(Who, K);
      if A.Right <= A.Left then Continue;
      if K = 0 then S := FTalkText else S := FOriginText;
      Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorPage; Canvas.Pen.Color := FColorBorder;
      Canvas.Rectangle(A);
      Face(Canvas, dfSmall); Canvas.Font.Color := FColorLink;
      if (K = FHotPart) and (Who = FHot) then Canvas.Font.Style := [fsUnderline];
      Canvas.Brush.Style := bsClear;
      Canvas.TextOut(A.Left + P(9), A.Top + (A.Bottom - A.Top - Canvas.TextHeight('Ág')) div 2, S);
    end;
  if IndexWidth = 0 then Exit;
  Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorBackground; Canvas.FillRect(Rect(0, 0, IndexWidth, ClientHeight));
  Cur := CurrentChapter;
  for I := 0 to High(FChapters) do
  begin
    A := IndexRect(I);
    Face(Canvas, dfIndex);
    if I = Cur then begin Canvas.Font.Color := FColorLink; Canvas.Font.Style := [fsBold]; end
    else if I = FHotIndex then begin Canvas.Font.Color := FColorText; Canvas.Font.Style := [fsUnderline]; end
    else Canvas.Font.Color := FColorMuted;
    S := FChapters[I].Title;
    if FNotes[I].Text <> '' then S := '• ' + S;
    Canvas.Brush.Style := bsClear;
    if Canvas.TextWidth(S) > A.Right - A.Left then
    begin
      while (S <> '') and (Canvas.TextWidth(S + '…') > A.Right - A.Left) do
      begin
        K := Length(S);
        while (K > 1) and (Ord(S[K]) and $C0 = $80) do Dec(K);
        SetLength(S, K - 1);
      end;
      S := S + '…';
    end;
    Canvas.TextOut(A.Left, A.Top + (A.Bottom - A.Top - Canvas.TextHeight('Ág')) div 2, S);
  end;
end;

{ ---------------- mouse e teclado ---------------- }

procedure TAIDocView.MouseMove(Shift: TShiftState; X, Y: Integer);
var I, N, K, Part: Integer; B: TRect;
begin
  inherited MouseMove(Shift, X, Y);
  N := -1; Part := -1;
  if X < IndexWidth then
    for I := 0 to High(FChapters) do if PtInRect(IndexRect(I), Point(X, Y)) then N := I;
  K := -1;
  if N < 0 then K := PieceAt(X, Y);
  if K >= 0 then
    for I := 0 to 1 do if PtInRect(ActionRect(K, I), Point(X, Y)) then Part := I;
  Cursor := crDefault;
  if (N >= 0) or (Part >= 0) or ((K >= 0) and Active(FPieces[K].Block, FPieces[K].Row)) then Cursor := crHandPoint
  else if (K >= 0) and (FPieces[K].ButtonText <> '') then
  begin
    B := FPieces[K].Button; Types.OffsetRect(B, PieceRect(K).Left, PieceRect(K).Top);
    if PtInRect(B, Point(X, Y)) then Cursor := crHandPoint;
    B := FPieces[K].Button2; Types.OffsetRect(B, PieceRect(K).Left, PieceRect(K).Top);
    if PtInRect(B, Point(X, Y)) then Cursor := crHandPoint;
  end;
  if (N = FHotIndex) and (K = FHot) and (Part = FHotPart) then Exit;
  FHotIndex := N; FHot := K; FHotPart := Part; Invalidate;
end;

procedure TAIDocView.MouseLeave;
begin
  inherited MouseLeave;
  FHot := -1; FHotIndex := -1; FHotPart := -1; Invalidate;
end;

procedure TAIDocView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var K: Integer; B: TRect;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then SetFocus;
  MouseMove(Shift, X, Y);
  if Button <> mbLeft then Exit;
  if FHotIndex >= 0 then begin ScrollToChapter(FChapters[FHotIndex].Id); Exit; end;
  K := FHot;
  if K < 0 then Exit;
  if FPieces[K].ButtonText <> '' then
  begin
    B := FPieces[K].Button; Types.OffsetRect(B, PieceRect(K).Left, PieceRect(K).Top);
    if PtInRect(B, Point(X, Y)) then begin PressNote(FChapters[FPieces[K].Chapter].Id); Exit; end;
    B := FPieces[K].Button2; Types.OffsetRect(B, PieceRect(K).Left, PieceRect(K).Top);
    if PtInRect(B, Point(X, Y)) then PressNote(FChapters[FPieces[K].Chapter].Id, True);
    Exit;
  end;
  if not Active(FPieces[K].Block, FPieces[K].Row) then Exit;
  FFocus := K; Invalidate;
  { clicar no trecho so mostra as acoes; clicar na acao faz }
  if FHotPart >= 0 then Act(K, FHotPart);
end;

function TAIDocView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
  if Result then Exit;
  SetScrollY(FScrollY - WheelDelta * P(60) div 120);
  Result := True;
end;

procedure TAIDocView.DoEnter;
begin
  inherited DoEnter; Invalidate;
end;

procedure TAIDocView.DoExit;
begin
  inherited DoExit; Invalidate;
end;

procedure TAIDocView.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_UP: MoveFocus(-1);
    VK_DOWN: MoveFocus(1);
    VK_PRIOR: SetScrollY(FScrollY - ClientHeight + P(60));
    VK_NEXT: SetScrollY(FScrollY + ClientHeight - P(60));
    VK_HOME: SetScrollY(0);
    VK_END: SetScrollY(MaxInt div 2);
    VK_RETURN: Act(FFocus, Ord(ssShift in Shift));
    VK_C: if (ssCtrl in Shift) and (FFocus >= 0) then Clipboard.AsText := FPieces[FFocus].Plain else Exit;
    else Exit;
  end;
  Key := 0;
end;

end.
