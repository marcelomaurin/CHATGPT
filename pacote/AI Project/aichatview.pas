unit aichatview;

{ Lazarus AI Suite - AI Project
  TAIChatView: conversa entre uma pessoa e um assistente, desenhada no Canvas.

  - Itens: fala da pessoa (direita), fala do assistente (esquerda), registro,
    separador de dia, cartao (titulo, texto, imagens, tabela pequena e botoes),
    espera (tres pontos) e falha. Um cartao respondido (Closed) encolhe para uma
    linha com o link de mudar.
  - Texto com **negrito**, quebra automatica, selecao com o mouse atravessando
    falas e copia (Ctrl+C).
  - SetItems troca a lista inteira sem mexer no que a pessoa esta lendo: quem
    estava no fim continua no fim; quem lia mais acima ve "Nova mensagem".
    Resposta comprida aparece pelo comeco, nao pelo fim.
  - Teclado: setas, PgUp, PgDn, Home e End rolam; esquerda e direita (ou Tab)
    andam entre os botoes; Enter e espaco acionam; 1 a 6 escolhem a opcao do
    cartao em foco.
  - So o que aparece e desenhado; a medida das palavras e guardada. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Types, Contnrs, Controls, Graphics, Forms, StdCtrls, ExtCtrls, Clipbrd,
  LCLType, LCLIntf, LResources;

type
  TAIChatItemKind = (cikUser, cikAssistant, cikNote, cikDay, cikCard, cikWait, cikFail);

  TAIChatStrings = array of string;

  TAIChatImage = record
    Picture: TGraphic;             // do dono: a vista nao libera
    Caption, Detail: string;
  end;

  TAIChatItem = record
    Id: string;
    Kind: TAIChatItemKind;
    Badge: string;                 // etiqueta em cima: quem fala, sobre o que
    Title, Text, Detail: string;   // titulo em negrito; Detail em cinza
    Rows: TAIChatStrings;          // tabela: colunas separadas por #9; a primeira linha e o titulo
    Images: array of TAIChatImage; // ate 6
    Buttons: TAIChatStrings;       // ate 6; o primeiro e o principal se MainButton
    MainButton: Boolean;
    Link: string;                  // texto do link no fim ("Corrigir", "Mudar")
    Accent: TColor;                // faixa a esquerda; clNone = sem
    Closed: Boolean;
    Tag: PtrInt;
  end;
  TAIChatItems = array of TAIChatItem;

  TAIChatButtonEvent = procedure(Sender: TObject; AItem, AButton: Integer) of object;
  TAIChatItemEvent = procedure(Sender: TObject; AItem: Integer) of object;

  TAIChatView = class(TCustomControl)
  private type
    TPart = (apPlain, apTitle, apDetail, apBadge, apLink);
    TFrag = record
      X, Y: Integer;               // dentro do item
      Start, Len: Integer;         // no texto corrido do item
      Part: TPart;
      Bold: Boolean;
    end;
    TBox = record
      Item: TAIChatItem;
      Plain: string;
      Frags: array of TFrag;
      Body: TRect;                 // caixa pintada
      Buttons, Images: array of TRect;
      Lines: array of Integer;     // riscos da tabela
      Top, Height: Integer;
      LineH: Integer;
    end;
    TSpot = record Item, Pos: Integer; end;
  private
    FBoxes: array of TBox;
    FBar: TScrollBar;
    FScrollY, FTotal, FLaidWidth: Integer;
    FMeasure: TBitmap;
    FWidths: TFPHashList;
    FScalePct, FMaxBubble: Integer;
    FSelA, FSelB: TSpot;
    FSelecting, FMoved: Boolean;
    FFocusItem, FFocusButton: Integer;
    FHotItem, FHotButton: Integer;
    FNewBelow, FSettingBar: Boolean;
    FDots: Integer;
    FTimer: TTimer;
    FNewText: string;
    FColorBackground, FColorCard, FColorBorder, FColorText, FColorMuted, FColorUser, FColorUserText,
    FColorSelection, FColorDanger, FColorLink: TColor;
    FOnButton: TAIChatButtonEvent;
    FOnLink: TAIChatItemEvent;
    FOnImage: TAIChatButtonEvent;
    FOnScroll: TNotifyEvent;
    function P(N: Integer): Integer;
    procedure SetScalePct(AValue: Integer);
    procedure SetNewText(const AValue: string);
    procedure PartFont(C: TCanvas; APart: TPart; ABold: Boolean);
    function WordWidth(const S: string; APart: TPart; ABold: Boolean): Integer;
    procedure LayoutText(var B: TBox; const S: string; APart: TPart; AX, AWidth: Integer; var Y: Integer; out AMax: Integer);
    procedure LayoutBox(var B: TBox);
    procedure LayoutAll;
    procedure Restack;
    procedure ScrollChanged(Sender: TObject);
    procedure SetScrollY(AValue: Integer);
    procedure DoTimer(Sender: TObject);
    function ViewWidth: Integer;
    function MaxScroll: Integer;
    function SpotAt(X, Y: Integer): TSpot;
    function NewPillRect: TRect;
    procedure HitTest(X, Y: Integer; out AItem, AButton, AImage: Integer; out ALink: Boolean);
    procedure PaintBox(I: Integer);
    procedure MoveFocus(ADelta: Integer);
    procedure RevealButton;
    function Less(const A, B: TSpot): Boolean;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { troca tudo; itens com o mesmo Id sao os mesmos }
    procedure SetItems(const A: TAIChatItems);
    procedure Clear;
    function Count: Integer;
    function Item(I: Integer): TAIChatItem;
    function IndexOfId(const AId: string): Integer;
    procedure ScrollToEnd;
    procedure ScrollToItem(I: Integer);
    function AtEnd: Boolean;
    function ItemVisible(I: Integer): Boolean;
    { em coordenadas da vista }
    function ItemRect(I: Integer): TRect;
    { a caixa pintada }
    function BubbleRect(I: Integer): TRect;
    function ButtonRect(I, AButton: Integer): TRect;
    procedure PressButton(I, AButton: Integer);
    procedure FocusCard(I: Integer);
    procedure SelectAll;
    procedure ClearSelection;
    function SelectedText: string;
    procedure CopySelection;
    { tem mensagem nova abaixo do que a pessoa esta lendo }
    property NewBelow: Boolean read FNewBelow;
    property FocusedItem: Integer read FFocusItem;
    property FocusedButton: Integer read FFocusButton;
    property ScrollY: Integer read FScrollY write SetScrollY;
    property ContentHeight: Integer read FTotal;
  published
    property Align;
    property Anchors;
    property Font;
    property ParentFont;
    property TabStop default True;
    { escala da tela, em % }
    property ScalePct: Integer read FScalePct write SetScalePct default 100;
    { largura maxima de uma fala, a 100% }
    property MaxBubble: Integer read FMaxBubble write FMaxBubble default 620;
    property NewText: string read FNewText write SetNewText;
    property ColorBackground: TColor read FColorBackground write FColorBackground;
    property ColorCard: TColor read FColorCard write FColorCard;
    property ColorBorder: TColor read FColorBorder write FColorBorder;
    property ColorText: TColor read FColorText write FColorText;
    property ColorMuted: TColor read FColorMuted write FColorMuted;
    property ColorUser: TColor read FColorUser write FColorUser;
    property ColorUserText: TColor read FColorUserText write FColorUserText;
    property ColorSelection: TColor read FColorSelection write FColorSelection;
    property ColorDanger: TColor read FColorDanger write FColorDanger;
    property ColorLink: TColor read FColorLink write FColorLink;
    property OnButton: TAIChatButtonEvent read FOnButton write FOnButton;
    property OnLink: TAIChatItemEvent read FOnLink write FOnLink;
    property OnImage: TAIChatButtonEvent read FOnImage write FOnImage;
    property OnScroll: TNotifyEvent read FOnScroll write FOnScroll;
    property OnKeyDown;
  end;

function AIChatItem(AKind: TAIChatItemKind; const AId, AText: string): TAIChatItem;
{ sem os ** do negrito }
function AIChatPlain(const S: string): string;

procedure Register;

implementation

const
  EDGE = 16;       { da borda da vista ao item }
  PAD = 14;        { dentro da caixa }
  GAP = 12;        { entre itens }

procedure Register;
begin
  RegisterComponents('AI Project', [TAIChatView]);
end;

function AIChatItem(AKind: TAIChatItemKind; const AId, AText: string): TAIChatItem;
begin
  Result := Default(TAIChatItem);
  Result.Kind := AKind; Result.Id := AId; Result.Text := AText;
  Result.Accent := clNone;
end;

function AIChatPlain(const S: string): string;
begin
  Result := StringReplace(S, '**', '', [rfReplaceAll]);
end;

constructor TAIChatView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  SetInitialBounds(0, 0, 480, 360);
  TabStop := True;
  DoubleBuffered := True;
  FScalePct := 100; FMaxBubble := 620;
  FColorBackground := RGBToColor(244, 246, 250); FColorCard := clWhite;
  FColorBorder := RGBToColor(226, 232, 240); FColorText := RGBToColor(15, 23, 42);
  FColorMuted := RGBToColor(100, 116, 139); FColorUser := RGBToColor(37, 99, 235);
  FColorUserText := clWhite; FColorSelection := RGBToColor(147, 197, 253);
  FColorDanger := RGBToColor(220, 38, 38); FColorLink := RGBToColor(37, 99, 235);
  FNewText := 'Nova mensagem';
  FFocusItem := -1; FFocusButton := -1; FHotItem := -1; FHotButton := -1;
  FSelA.Item := -1; FSelB.Item := -1;
  FMeasure := TBitmap.Create;
  FMeasure.SetSize(4, 4);
  FWidths := TFPHashList.Create;
  FBar := TScrollBar.Create(Self);
  FBar.Parent := Self; FBar.Kind := sbVertical; FBar.Align := alRight; FBar.TabStop := False;
  FBar.OnChange := @ScrollChanged;
  FBar.Visible := False;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 400; FTimer.Enabled := False; FTimer.OnTimer := @DoTimer;
end;

destructor TAIChatView.Destroy;
begin
  FWidths.Free;
  FMeasure.Free;
  inherited Destroy;
end;

function TAIChatView.P(N: Integer): Integer;
begin
  Result := MulDiv(N, FScalePct, 100);
end;

procedure TAIChatView.SetScalePct(AValue: Integer);
begin
  if (AValue < 50) or (AValue = FScalePct) then Exit;
  FScalePct := AValue;
  FWidths.Clear;
  LayoutAll;
end;

procedure TAIChatView.SetNewText(const AValue: string);
begin
  FNewText := AValue;
  Invalidate;
end;

procedure TAIChatView.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  if FWidths = nil then Exit;
  FWidths.Clear;
  LayoutAll;
end;

{ ---------------- medidas ---------------- }

procedure TAIChatView.PartFont(C: TCanvas; APart: TPart; ABold: Boolean);
begin
  C.Font.Assign(Font);
  if C.Font.Size = 0 then C.Font.Size := 10;
  if APart in [apDetail, apBadge] then C.Font.Size := Max(8, C.Font.Size - 1);
  if ABold or (APart in [apTitle, apBadge]) then C.Font.Style := [fsBold] else C.Font.Style := [];
end;

{ as larguras ficam guardadas: a mesma palavra aparece centenas de vezes }
function TAIChatView.WordWidth(const S: string; APart: TPart; ABold: Boolean): Integer;
var Key: ShortString; V: PtrInt;
begin
  if S = '' then Exit(0);
  Key := Chr(48 + Ord(APart) * 2 + Ord(ABold)) + S;
  if Length(S) < 250 then
  begin
    V := PtrInt(FWidths.Find(Key));
    if V > 0 then Exit(V - 1);
  end;
  PartFont(FMeasure.Canvas, APart, ABold);
  Result := FMeasure.Canvas.TextWidth(S);
  if Length(S) < 250 then FWidths.Add(Key, Pointer(PtrInt(Result + 1)));
end;

{ Quebra S em pedacos que cabem em AWidth. Palavra maior que a linha e cortada
  em caracteres inteiros; texto sem espaco (chines) quebra em qualquer letra. }
procedure TAIChatView.LayoutText(var B: TBox; const S: string; APart: TPart; AX, AWidth: Integer; var Y: Integer; out AMax: Integer);
var
  I, X, Base, N: Integer; Bold: Boolean; Cur: string; LineH: Integer;

  function CharLen(const T: string; K: Integer): Integer;
  begin
    case T[K] of
      #$C0..#$DF: Result := 2;
      #$E0..#$EF: Result := 3;
      #$F0..#$F7: Result := 4;
      else Result := 1;
    end;
    if K + Result - 1 > Length(T) then Result := Length(T) - K + 1;
  end;

  procedure Emit(const T: string);
  var K: Integer;
  begin
    if T = '' then Exit;
    K := Length(B.Frags);
    { junta ao pedaco anterior da mesma linha, para desenhar de uma vez }
    if (K > 0) and (B.Frags[K - 1].Y = Y) and (B.Frags[K - 1].Bold = Bold) and (B.Frags[K - 1].Part = APart) and
      (B.Frags[K - 1].Start + B.Frags[K - 1].Len = Length(B.Plain) + 1) then
      Inc(B.Frags[K - 1].Len, Length(T))
    else
    begin
      SetLength(B.Frags, K + 1);
      with B.Frags[K] do
      begin X := AX + Base; Start := Length(B.Plain) + 1; Len := Length(T); Part := APart; end;
      B.Frags[K].Y := Y; B.Frags[K].Bold := Bold;
    end;
    B.Plain := B.Plain + T;
  end;

  procedure NewLine;
  begin
    AMax := Max(AMax, X);
    X := 0; Base := 0; Inc(Y, LineH);
  end;

  procedure PutWord(const T: string);
  var W, K, L: Integer; Part2: string;
  begin
    if T = '' then Exit;
    W := WordWidth(T, APart, Bold);
    if (X > 0) and (X + W > AWidth) and (W <= AWidth) then
    begin
      if T = ' ' then begin B.Plain := B.Plain + ' '; NewLine; Exit; end;
      NewLine;
    end;
    if X + W <= AWidth then
    begin
      if (T = ' ') and (X = 0) then begin B.Plain := B.Plain + T; Exit; end;
      Base := X; Emit(T); Inc(X, W);
      Exit;
    end;
    { palavra maior que a linha }
    Part2 := ''; K := 1;
    while K <= Length(T) do
    begin
      L := CharLen(T, K);
      if (X + WordWidth(Part2 + Copy(T, K, L), APart, Bold) > AWidth) and ((Part2 <> '') or (X > 0)) then
      begin
        if Part2 <> '' then begin Base := X; Emit(Part2); Inc(X, WordWidth(Part2, APart, Bold)); Part2 := ''; end;
        NewLine;
      end;
      Part2 := Part2 + Copy(T, K, L);
      Inc(K, L);
    end;
    Base := X; Emit(Part2); Inc(X, WordWidth(Part2, APart, Bold));
  end;

begin
  AMax := 0; X := 0; Base := 0; Bold := False; Cur := '';
  PartFont(FMeasure.Canvas, APart, False);
  LineH := FMeasure.Canvas.TextHeight('Ágj') + P(3);
  if B.LineH = 0 then B.LineH := LineH;
  I := 1;
  while I <= Length(S) do
  begin
    if (S[I] = '*') and (I < Length(S)) and (S[I + 1] = '*') then
    begin
      PutWord(Cur); Cur := '';
      Bold := not Bold; Inc(I, 2); Continue;
    end;
    case S[I] of
      #13: ;
      #10: begin PutWord(Cur); Cur := ''; B.Plain := B.Plain + #10; NewLine; end;
      ' ', #9: begin PutWord(Cur); Cur := ''; PutWord(' '); end;
      #$E0..#$EF:
        begin
          N := CharLen(S, I);
          { ideogramas e kana: cada um e uma palavra }
          if S[I] in [#$E3..#$E9] then begin PutWord(Cur); Cur := ''; PutWord(Copy(S, I, N)); end
          else Cur := Cur + Copy(S, I, N);
          Inc(I, N); Continue;
        end;
      else Cur := Cur + S[I];
    end;
    Inc(I);
  end;
  PutWord(Cur);
  NewLine;
end;

{ a barra tem lugar reservado: aparecer ou sumir nao muda a quebra do texto }
function TAIChatView.ViewWidth: Integer;
begin
  Result := Max(P(160), ClientWidth - FBar.Width);
end;

procedure TAIChatView.LayoutBox(var B: TBox);
var
  VW, Side, Lead, Inner, W, Y, Mx, Used, Dx, BH, I: Integer; Bubble: Boolean;

  procedure Say(const S: string; APart: TPart; ASpace: Integer);
  begin
    if S = '' then Exit;
    if B.Plain <> '' then begin B.Plain := B.Plain + #10; Inc(Y, ASpace); end;
    LayoutText(B, S, APart, P(PAD) + Lead, Inner, Y, Mx);
    Used := Max(Used, Mx);
  end;

  procedure PlaceImages;
  var N, Cols, CW, IH, K, Row, TY, Bottom, M2: Integer;
  begin
    N := Min(6, Length(B.Item.Images));
    SetLength(B.Images, N);
    if N = 0 then Exit;
    Inc(Y, P(8));
    Cols := EnsureRange(Inner div P(150), 1, Min(3, N));
    CW := (Inner - (Cols - 1) * P(10)) div Cols;
    IH := Min(P(120), CW * 3 div 4);
    Row := 0; Bottom := Y;
    for K := 0 to N - 1 do
    begin
      if (K > 0) and (K mod Cols = 0) then begin Inc(Row); Y := Bottom + P(10); end;
      B.Images[K] := Rect(P(PAD) + Lead + (K mod Cols) * (CW + P(10)), Y, 0, Y + IH);
      B.Images[K].Right := B.Images[K].Left + CW;
      TY := Y + IH + P(4);
      B.Plain := B.Plain + #10;
      if B.Item.Images[K].Caption <> '' then LayoutText(B, B.Item.Images[K].Caption, apTitle, B.Images[K].Left, CW, TY, M2);
      if B.Item.Images[K].Detail <> '' then
      begin
        B.Plain := B.Plain + #10;
        LayoutText(B, B.Item.Images[K].Detail, apDetail, B.Images[K].Left, CW, TY, M2);
      end;
      Bottom := Max(Bottom, TY);
    end;
    Y := Bottom; Used := Inner;
  end;

  procedure PlaceRows;
  var R, C, Cols, CW, TY, Bottom, M2: Integer; L: TStringList; Pt: TPart;
  begin
    if Length(B.Item.Rows) = 0 then Exit;
    Inc(Y, P(8));
    L := TStringList.Create;
    try
      L.StrictDelimiter := True; L.Delimiter := #9; L.QuoteChar := #0;
      Cols := 1;
      for R := 0 to High(B.Item.Rows) do begin L.DelimitedText := B.Item.Rows[R]; Cols := Max(Cols, L.Count); end;
      CW := (Inner - (Cols - 1) * P(10)) div Cols;
      for R := 0 to High(B.Item.Rows) do
      begin
        L.DelimitedText := B.Item.Rows[R];
        Bottom := Y;
        if R = 0 then Pt := apTitle else Pt := apPlain;
        for C := 0 to L.Count - 1 do
        begin
          TY := Y;
          if C = 0 then B.Plain := B.Plain + #10 else B.Plain := B.Plain + #9;
          LayoutText(B, L[C], Pt, P(PAD) + Lead + C * (CW + P(10)), CW, TY, M2);
          Bottom := Max(Bottom, TY);
        end;
        Y := Bottom + P(3);
        SetLength(B.Lines, Length(B.Lines) + 1); B.Lines[High(B.Lines)] := Y;
        Inc(Y, P(4));
      end;
    finally
      L.Free;
    end;
    Used := Inner;
  end;

  procedure PlaceButtons;
  var N, K, X, BW: Integer;
  begin
    N := Min(6, Length(B.Item.Buttons));
    SetLength(B.Buttons, N);
    if N = 0 then Exit;
    Inc(Y, P(8));
    X := 0;
    for K := 0 to N - 1 do Inc(X, WordWidth(B.Item.Buttons[K], apPlain, True) + P(36));
    if X - P(8) <= Inner then
    begin
      Used := Max(Used, X - P(8));
      X := P(PAD) + Lead;
      for K := 0 to N - 1 do
      begin
        BW := WordWidth(B.Item.Buttons[K], apPlain, True) + P(28);
        B.Buttons[K] := Rect(X, Y, X + BW, Y + BH);
        Inc(X, BW + P(8));
      end;
      Inc(Y, BH);
    end
    else
    begin
      { nao cabem lado a lado: um embaixo do outro, na largura toda }
      Used := Inner;
      for K := 0 to N - 1 do
      begin
        B.Buttons[K] := Rect(P(PAD) + Lead, Y, P(PAD) + Lead + Inner, Y + BH);
        Inc(Y, BH + P(6));
      end;
      Dec(Y, P(6));
    end;
  end;

begin
  VW := ViewWidth; BH := P(34);
  if VW < P(420) then Side := P(10) else Side := P(EDGE);
  B.Plain := ''; B.Frags := nil; B.Buttons := nil; B.Images := nil; B.Lines := nil; B.LineH := 0;
  B.Body := Rect(0, 0, 0, 0);
  Used := 0; Lead := 0; Y := 0;
  if B.Item.Kind in [cikNote, cikDay] then
  begin
    Inner := VW - 2 * Side;
    LayoutText(B, B.Item.Text, apDetail, Side, Inner, Y, Used);
    if B.Item.Kind = cikDay then
      for I := 0 to High(B.Frags) do Inc(B.Frags[I].X, (Inner - Used) div 2)
    else if B.Item.Link <> '' then
    begin
      { o link continua na mesma linha quando cabe }
      B.Plain := B.Plain + ' ';
      if Used + P(8) + WordWidth(B.Item.Link, apLink, False) <= Inner then
      begin Dec(Y, B.LineH); LayoutText(B, B.Item.Link, apLink, Side + Used + P(8), Inner - Used, Y, Mx); end
      else LayoutText(B, B.Item.Link, apLink, Side, Inner, Y, Mx);
    end;
    B.Height := Y;
    Exit;
  end;
  if (B.Item.Accent <> clNone) or (B.Item.Kind = cikFail) then Lead := P(4);
  Bubble := B.Item.Kind in [cikUser, cikAssistant, cikWait];
  if Bubble then W := Min(P(FMaxBubble), VW - 2 * Side - (VW - 2 * Side) div 10) else W := Min(P(FMaxBubble + 80), VW - 2 * Side);
  Inner := W - 2 * P(PAD) - Lead;
  Y := P(11);
  Say(B.Item.Badge, apBadge, 0);
  if B.Item.Closed then
  begin
    Say('✓ ' + B.Item.Title, apPlain, P(2));
    Say(B.Item.Link, apLink, P(2));
  end
  else
  begin
    Say(B.Item.Title, apTitle, P(4));
    if B.Item.Kind = cikWait then
    begin
      Dec(Inner, P(34));
      LayoutText(B, B.Item.Text + ' ', apPlain, P(PAD) + Lead + P(34), Inner, Y, Mx);
      Used := Max(Used, Mx + P(34)); Inc(Inner, P(34));
    end
    else Say(B.Item.Text, apPlain, P(4));
    PlaceImages;
    PlaceRows;
    Say(B.Item.Detail, apDetail, P(6));
    PlaceButtons;
    Say(B.Item.Link, apLink, P(6));
  end;
  Inc(Y, P(11));
  if Bubble or B.Item.Closed then W := Min(W, Used + 2 * P(PAD) + Lead);
  if B.Item.Kind = cikUser then Dx := VW - Side - W else Dx := Side;
  for I := 0 to High(B.Frags) do Inc(B.Frags[I].X, Dx);
  for I := 0 to High(B.Buttons) do Types.OffsetRect(B.Buttons[I], Dx, 0);
  for I := 0 to High(B.Images) do Types.OffsetRect(B.Images[I], Dx, 0);
  B.Body := Rect(Dx, 0, Dx + W, Y);
  B.Height := Y;
end;

procedure TAIChatView.LayoutAll;
var I: Integer; End_: Boolean; Id: string; Off, K: Integer;
begin
  if not HandleAllocated and (ClientWidth < 20) then Exit;
  End_ := AtEnd; Id := ''; Off := 0;
  for I := 0 to High(FBoxes) do
    if FBoxes[I].Top + FBoxes[I].Height > FScrollY then begin Id := FBoxes[I].Item.Id; Off := FScrollY - FBoxes[I].Top; Break; end;
  FLaidWidth := ViewWidth;
  for I := 0 to High(FBoxes) do LayoutBox(FBoxes[I]);
  Restack;
  if End_ then FScrollY := MaxScroll
  else begin K := IndexOfId(Id); if K >= 0 then FScrollY := FBoxes[K].Top + Off; end;
  SetScrollY(FScrollY);
  Invalidate;
end;

procedure TAIChatView.Restack;
var I, Y: Integer;
begin
  Y := P(GAP);
  for I := 0 to High(FBoxes) do
  begin
    FBoxes[I].Top := Y;
    Inc(Y, FBoxes[I].Height + P(GAP));
  end;
  FTotal := Y;
end;

function TAIChatView.MaxScroll: Integer;
begin
  Result := Max(0, FTotal - ClientHeight);
end;

function TAIChatView.AtEnd: Boolean;
begin
  Result := FScrollY >= MaxScroll - P(6);
end;

procedure TAIChatView.SetScrollY(AValue: Integer);
var M: Integer;
begin
  M := MaxScroll;
  AValue := EnsureRange(AValue, 0, M);
  FSettingBar := True;
  try
    FBar.Visible := M > 0;
    if M > 0 then
    begin
      FBar.SetParams(AValue, 0, Max(1, FTotal), Max(1, ClientHeight));
      FBar.SmallChange := P(40); FBar.LargeChange := Max(1, ClientHeight - P(40));
    end;
  finally
    FSettingBar := False;
  end;
  FScrollY := AValue;
  if AtEnd then FNewBelow := False;
  Invalidate;
  if Assigned(FOnScroll) then FOnScroll(Self);
end;

procedure TAIChatView.ScrollChanged(Sender: TObject);
begin
  if not FSettingBar then SetScrollY(FBar.Position);
end;

procedure TAIChatView.DoTimer(Sender: TObject);
begin
  FDots := (FDots + 1) mod 3;
  Invalidate;
end;

{ ---------------- itens ---------------- }

function SameStrings(const A, B: TAIChatStrings): Boolean;
var I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then for I := 0 to High(A) do if A[I] <> B[I] then Exit(False);
end;

function SameItem(const A, B: TAIChatItem): Boolean;
var I: Integer;
begin
  Result := (A.Id = B.Id) and (A.Kind = B.Kind) and (A.Badge = B.Badge) and (A.Title = B.Title) and (A.Text = B.Text) and
    (A.Detail = B.Detail) and (A.Link = B.Link) and (A.Closed = B.Closed) and (A.Accent = B.Accent) and (A.MainButton = B.MainButton) and
    SameStrings(A.Buttons, B.Buttons) and SameStrings(A.Rows, B.Rows) and (Length(A.Images) = Length(B.Images));
  if Result then
    for I := 0 to High(A.Images) do
      if (A.Images[I].Picture <> B.Images[I].Picture) or (A.Images[I].Caption <> B.Images[I].Caption) or
        (A.Images[I].Detail <> B.Images[I].Detail) then Exit(False);
end;

procedure TAIChatView.SetItems(const A: TAIChatItems);
var
  Old: array of TBox; Known: TFPHashList; I, J, Off, FirstNew: Integer;
  WasEnd, Appended, Wait: Boolean; Anchor, FocusId: string;
begin
  WasEnd := (Length(FBoxes) = 0) or AtEnd;
  Anchor := ''; Off := 0; FocusId := '';
  if (FFocusItem >= 0) and (FFocusItem <= High(FBoxes)) then FocusId := FBoxes[FFocusItem].Item.Id;
  for I := 0 to High(FBoxes) do
    if FBoxes[I].Top + FBoxes[I].Height > FScrollY then
    begin Anchor := FBoxes[I].Item.Id; Off := FScrollY - FBoxes[I].Top; Break; end;
  Old := FBoxes;
  Known := TFPHashList.Create;
  try
    for I := 0 to High(Old) do Known.Add(Copy(Old[I].Item.Id, 1, 255), Pointer(PtrInt(I + 1)));
    FBoxes := nil;
    SetLength(FBoxes, Length(A));
    FirstNew := -1; Wait := False; Appended := False;
    for I := 0 to High(A) do
    begin
      J := PtrInt(Known.Find(Copy(A[I].Id, 1, 255))) - 1;
      if (J >= 0) and (FLaidWidth = ViewWidth) and SameItem(A[I], Old[J].Item) then
      begin
        FBoxes[I] := Old[J]; FBoxes[I].Item := A[I];
      end
      else
      begin
        FBoxes[I] := Default(TBox);
        FBoxes[I].Item := A[I];
        LayoutBox(FBoxes[I]);
      end;
      if (J < 0) and (Length(Old) > 0) then
      begin
        if (FirstNew < 0) and (A[I].Kind in [cikAssistant, cikCard, cikFail]) then FirstNew := I;
        Appended := True;
      end;
      Wait := Wait or (A[I].Kind = cikWait);
    end;
  finally
    Known.Free;
  end;
  FLaidWidth := ViewWidth;
  Restack;
  FHotItem := -1; FHotButton := -1;
  { a selecao so continua se as falas dela sao as mesmas }
  if (FSelA.Item > High(FBoxes)) or (FSelB.Item > High(FBoxes)) or
    ((FSelA.Item >= 0) and ((FSelA.Item > High(Old)) or (Old[FSelA.Item].Item.Id <> FBoxes[FSelA.Item].Item.Id))) then ClearSelection;
  FFocusItem := IndexOfId(FocusId);
  if (FFocusItem < 0) or (FFocusButton > Length(FBoxes[FFocusItem].Buttons)) or FBoxes[FFocusItem].Item.Closed then
  begin FFocusItem := -1; FFocusButton := -1; end;
  if WasEnd then
  begin
    FScrollY := MaxScroll;
    { resposta maior que a tela: mostra o comeco dela }
    if (FirstNew >= 0) and (FBoxes[FirstNew].Top - P(GAP) < FScrollY) then FScrollY := FBoxes[FirstNew].Top - P(GAP);
  end
  else
  begin
    I := IndexOfId(Anchor);
    if I >= 0 then FScrollY := FBoxes[I].Top + Off;
    if Appended then FNewBelow := True;
  end;
  SetScrollY(FScrollY);
  FTimer.Enabled := Wait;
end;

procedure TAIChatView.Clear;
begin
  SetItems(nil);
end;

function TAIChatView.Count: Integer;
begin
  Result := Length(FBoxes);
end;

function TAIChatView.Item(I: Integer): TAIChatItem;
begin
  if (I < 0) or (I > High(FBoxes)) then raise EListError.CreateFmt('indice de fala invalido: %d', [I]);
  Result := FBoxes[I].Item;
end;

function TAIChatView.IndexOfId(const AId: string): Integer;
var I: Integer;
begin
  if AId <> '' then
    for I := High(FBoxes) downto 0 do if FBoxes[I].Item.Id = AId then Exit(I);
  Result := -1;
end;

procedure TAIChatView.ScrollToEnd;
begin
  SetScrollY(MaxScroll);
end;

procedure TAIChatView.ScrollToItem(I: Integer);
begin
  if (I >= 0) and (I <= High(FBoxes)) then SetScrollY(FBoxes[I].Top - P(GAP));
end;

function TAIChatView.ItemRect(I: Integer): TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if (I < 0) or (I > High(FBoxes)) then Exit;
  Result := Rect(0, FBoxes[I].Top - FScrollY, ViewWidth, FBoxes[I].Top + FBoxes[I].Height - FScrollY);
end;

function TAIChatView.BubbleRect(I: Integer): TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if (I < 0) or (I > High(FBoxes)) then Exit;
  Result := FBoxes[I].Body;
  Types.OffsetRect(Result, 0, FBoxes[I].Top - FScrollY);
end;

function TAIChatView.ItemVisible(I: Integer): Boolean;
var R: TRect;
begin
  R := ItemRect(I);
  Result := (R.Bottom > R.Top) and (R.Bottom > 0) and (R.Top < ClientHeight);
end;

function TAIChatView.ButtonRect(I, AButton: Integer): TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if (I < 0) or (I > High(FBoxes)) or (AButton < 0) or (AButton > High(FBoxes[I].Buttons)) then Exit;
  Result := FBoxes[I].Buttons[AButton];
  Types.OffsetRect(Result, 0, FBoxes[I].Top - FScrollY);
end;

procedure TAIChatView.PressButton(I, AButton: Integer);
begin
  if (I < 0) or (I > High(FBoxes)) or (AButton < 0) then Exit;
  if AButton < Length(FBoxes[I].Buttons) then
  begin
    if Assigned(FOnButton) then FOnButton(Self, I, AButton);
  end
  else if (AButton = Length(FBoxes[I].Buttons)) and (FBoxes[I].Item.Link <> '') and Assigned(FOnLink) then FOnLink(Self, I);
end;

procedure TAIChatView.FocusCard(I: Integer);
begin
  if (I < 0) or (I > High(FBoxes)) then Exit;
  FFocusItem := I; FFocusButton := 0;
  RevealButton;
  if CanFocus then SetFocus;
end;

{ anda por botoes e links, na ordem da conversa }
procedure TAIChatView.MoveFocus(ADelta: Integer);
var I, B: Integer;

  function Slots(K: Integer): Integer;
  begin
    Result := Length(FBoxes[K].Buttons) + Ord(FBoxes[K].Item.Link <> '');
  end;

begin
  I := FFocusItem; B := FFocusButton + ADelta;
  if I < 0 then
  begin
    { comeca pelo cartao mais novo }
    I := High(FBoxes);
    while (I >= 0) and (Slots(I) = 0) do Dec(I);
    B := 0;
  end
  else if B < 0 then
  begin
    repeat Dec(I) until (I < 0) or (Slots(I) > 0);
    if I >= 0 then B := Slots(I) - 1;
  end
  else if B >= Slots(I) then
  begin
    repeat Inc(I) until (I > High(FBoxes)) or (Slots(I) > 0);
    B := 0;
  end;
  if (I < 0) or (I > High(FBoxes)) then Exit;
  FFocusItem := I; FFocusButton := B;
  RevealButton;
end;

procedure TAIChatView.RevealButton;
var R: TRect;
begin
  Invalidate;
  if FFocusItem < 0 then Exit;
  R := ItemRect(FFocusItem);
  if FFocusButton < Length(FBoxes[FFocusItem].Buttons) then R := ButtonRect(FFocusItem, FFocusButton);
  if R.Bottom > ClientHeight - P(8) then SetScrollY(FScrollY + R.Bottom - ClientHeight + P(12))
  else if R.Top < P(8) then SetScrollY(FScrollY + R.Top - P(12));
end;

{ ---------------- selecao ---------------- }

function TAIChatView.Less(const A, B: TSpot): Boolean;
begin
  Result := (A.Item < B.Item) or ((A.Item = B.Item) and (A.Pos < B.Pos));
end;

function TAIChatView.SpotAt(X, Y: Integer): TSpot;
var I, K, Best, D, BestD, N, W, Prev: Integer; F: TFrag; S: string;
begin
  Result.Item := -1; Result.Pos := 0;
  if Length(FBoxes) = 0 then Exit;
  Inc(Y, FScrollY);
  I := 0;
  while (I < High(FBoxes)) and (Y >= FBoxes[I].Top + FBoxes[I].Height + P(GAP) div 2) do Inc(I);
  Result.Item := I;
  Dec(Y, FBoxes[I].Top);
  Best := -1; BestD := MaxInt;
  for K := 0 to High(FBoxes[I].Frags) do
  begin
    F := FBoxes[I].Frags[K];
    D := 0;
    if Y < F.Y then D := (F.Y - Y) * 1000 else if Y >= F.Y + FBoxes[I].LineH then D := (Y - F.Y - FBoxes[I].LineH + 1) * 1000;
    if X < F.X then Inc(D, F.X - X);
    if (D < BestD) or ((D = BestD) and (X >= F.X)) then begin Best := K; BestD := D; end;
  end;
  if Best < 0 then Exit;
  { na mesma linha, o pedaco mais a direita que comeca antes de X }
  for K := 0 to High(FBoxes[I].Frags) do
    if (FBoxes[I].Frags[K].Y = FBoxes[I].Frags[Best].Y) and (FBoxes[I].Frags[K].X <= X) and
      (FBoxes[I].Frags[K].X > FBoxes[I].Frags[Best].X) then Best := K;
  F := FBoxes[I].Frags[Best];
  S := Copy(FBoxes[I].Plain, F.Start, F.Len);
  PartFont(FMeasure.Canvas, F.Part, F.Bold);
  N := 0; Prev := 0;
  while N < Length(S) do
  begin
    K := 1;
    while (N + K < Length(S)) and (Ord(S[N + K + 1]) and $C0 = $80) do Inc(K);
    W := FMeasure.Canvas.TextWidth(Copy(S, 1, N + K));
    if F.X + (Prev + W) div 2 >= X then Break;
    Inc(N, K); Prev := W;
  end;
  Result.Pos := F.Start - 1 + N;
end;

procedure TAIChatView.ClearSelection;
begin
  FSelA.Item := -1; FSelB.Item := -1; FSelA.Pos := 0; FSelB.Pos := 0;
  Invalidate;
end;

procedure TAIChatView.SelectAll;
begin
  if Length(FBoxes) = 0 then Exit;
  FSelA.Item := 0; FSelA.Pos := 0;
  FSelB.Item := High(FBoxes); FSelB.Pos := Length(FBoxes[High(FBoxes)].Plain);
  Invalidate;
end;

function TAIChatView.SelectedText: string;
var A, B, T: TSpot; I, P0, P1: Integer;
begin
  Result := '';
  if (FSelA.Item < 0) or (FSelB.Item < 0) then Exit;
  A := FSelA; B := FSelB;
  if Less(B, A) then begin T := A; A := B; B := T; end;
  for I := A.Item to Min(B.Item, High(FBoxes)) do
  begin
    P0 := 0; P1 := Length(FBoxes[I].Plain);
    if I = A.Item then P0 := A.Pos;
    if I = B.Item then P1 := B.Pos;
    if I > A.Item then Result := Result + LineEnding + LineEnding;
    Result := Result + Trim(Copy(FBoxes[I].Plain, P0 + 1, P1 - P0));
  end;
  Result := StringReplace(Result, #13#10, #10, [rfReplaceAll]);
  Result := StringReplace(Result, #10, LineEnding, [rfReplaceAll]);
end;

procedure TAIChatView.CopySelection;
var S: string;
begin
  S := SelectedText;
  if S <> '' then Clipboard.AsText := S;
end;

{ ---------------- pintura ---------------- }

function TAIChatView.NewPillRect: TRect;
var W: Integer;
begin
  W := WordWidth(FNewText + '  ↓', apPlain, True) + P(28);
  Result := Bounds((ViewWidth - W) div 2, ClientHeight - P(44), W, P(32));
end;

procedure TAIChatView.PaintBox(I: Integer);
var
  Y0, K, N0, N1, X0, X1, R0: Integer; R: TRect; F: TFrag; S: string; A, B, T: TSpot; Pic: TGraphic; Z: Double; Main: Boolean;
  Radius: Integer; Fore: TColor;
begin
  with FBoxes[I] do
  begin
    Y0 := Top - FScrollY;
    Radius := P(12);
    if Body.Right > Body.Left then
    begin
      R := Body; Types.OffsetRect(R, 0, Y0);
      if Item.Kind = cikUser then begin Canvas.Brush.Color := FColorUser; Canvas.Pen.Color := FColorUser; end
      else begin Canvas.Brush.Color := FColorCard; Canvas.Pen.Color := FColorBorder; end;
      if Item.Kind = cikFail then Canvas.Pen.Color := FColorDanger;
      Canvas.Pen.Width := 1; Canvas.Pen.Style := psSolid; Canvas.Brush.Style := bsSolid;
      if (Item.Accent <> clNone) or (Item.Kind = cikFail) then
      begin
        { faixa: a caixa inteira na cor e, por cima, a caixa branca deslocada }
        if Item.Kind = cikFail then Canvas.Brush.Color := FColorDanger else Canvas.Brush.Color := Item.Accent;
        Canvas.Pen.Color := Canvas.Brush.Color;
        Canvas.RoundRect(R.Left, R.Top, R.Left + 3 * Radius, R.Bottom, Radius, Radius);
        Canvas.Brush.Color := FColorCard;
        if Item.Kind <> cikFail then Canvas.Pen.Color := FColorBorder;
        Canvas.RoundRect(R.Left + P(4), R.Top, R.Right, R.Bottom, Radius, Radius);
      end
      else Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, Radius, Radius);
    end;
    { selecao }
    A := FSelA; B := FSelB;
    if Less(B, A) then begin T := A; A := B; B := T; end;
    for K := 0 to High(Frags) do
    begin
      F := Frags[K];
      if (Y0 + F.Y > ClientHeight) or (Y0 + F.Y + LineH < 0) then Continue;
      S := Copy(Plain, F.Start, F.Len);
      PartFont(Canvas, F.Part, F.Bold);
      if (A.Item >= 0) and (I >= A.Item) and (I <= B.Item) then
      begin
        N0 := 0; N1 := F.Len;
        if I = A.Item then N0 := EnsureRange(A.Pos - F.Start + 1, 0, F.Len);
        if I = B.Item then N1 := EnsureRange(B.Pos - F.Start + 1, 0, F.Len);
        if N1 > N0 then
        begin
          X0 := F.X + Canvas.TextWidth(Copy(S, 1, N0)); X1 := F.X + Canvas.TextWidth(Copy(S, 1, N1));
          Canvas.Brush.Style := bsSolid;
          if Item.Kind = cikUser then Canvas.Brush.Color := FColorText else Canvas.Brush.Color := FColorSelection;
          Canvas.FillRect(X0, Y0 + F.Y, X1, Y0 + F.Y + LineH);
        end;
      end;
      Fore := FColorText;
      if Item.Kind = cikUser then Fore := FColorUserText
      else if F.Part = apLink then Fore := FColorLink
      else if (F.Part = apDetail) or (Item.Kind in [cikNote, cikDay]) then Fore := FColorMuted
      else if F.Part = apBadge then
        if Item.Accent <> clNone then Fore := Item.Accent else Fore := FColorLink;
      Canvas.Font.Color := Fore;
      Canvas.Brush.Style := bsClear;
      if F.Part = apLink then
      begin
        Canvas.Font.Style := [fsUnderline];
        if Focused and (FFocusItem = I) and (FFocusButton = Length(Buttons)) then Canvas.Font.Style := [fsUnderline, fsBold];
      end;
      Canvas.TextOut(F.X, Y0 + F.Y, S);
    end;
    { riscos da tabela }
    Canvas.Pen.Color := FColorBorder; Canvas.Pen.Width := 1;
    for K := 0 to High(Lines) do Canvas.Line(Body.Left + P(PAD), Y0 + Lines[K], Body.Right - P(PAD), Y0 + Lines[K]);
    { imagens: inteiras, no meio do quadro }
    for K := 0 to High(Images) do
    begin
      R := Images[K]; Types.OffsetRect(R, 0, Y0);
      Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorBackground; Canvas.Pen.Color := FColorBorder;
      Canvas.Rectangle(R);
      Pic := Item.Images[K].Picture;
      if (Pic <> nil) and not Pic.Empty and (Pic.Width > 0) and (Pic.Height > 0) then
      begin
        InflateRect(R, -P(4), -P(4));
        Z := Min((R.Right - R.Left) / Pic.Width, (R.Bottom - R.Top) / Pic.Height);
        X0 := Round(Pic.Width * Z); R0 := Round(Pic.Height * Z);
        X1 := (R.Left + R.Right - X0) div 2; N0 := (R.Top + R.Bottom - R0) div 2;
        Canvas.StretchDraw(Rect(X1, N0, X1 + X0, N0 + R0), Pic);
      end;
    end;
    for K := 0 to High(Buttons) do
    begin
      R := Buttons[K]; Types.OffsetRect(R, 0, Y0);
      Main := (K = 0) and Item.MainButton;
      Canvas.Brush.Style := bsSolid; Canvas.Pen.Width := 1; Canvas.Pen.Style := psSolid;
      if Main then begin Canvas.Brush.Color := FColorUser; Canvas.Pen.Color := FColorUser; end
      else
      begin
        Canvas.Brush.Color := FColorCard; Canvas.Pen.Color := FColorMuted;
        if (FHotItem = I) and (FHotButton = K) then begin Canvas.Brush.Color := FColorBackground; Canvas.Pen.Color := FColorUser; end;
      end;
      if Focused and (FFocusItem = I) and (FFocusButton = K) then
      begin
        { foco visivel: contorno de fora }
        T.Item := Canvas.Pen.Color; T.Pos := Canvas.Brush.Color;
        Canvas.Pen.Color := FColorText; Canvas.Pen.Width := 2; Canvas.Brush.Style := bsClear;
        Canvas.RoundRect(R.Left - 3, R.Top - 3, R.Right + 3, R.Bottom + 3, P(12), P(12));
        Canvas.Pen.Width := 1; Canvas.Pen.Color := T.Item; Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := T.Pos;
      end;
      Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, P(10), P(10));
      PartFont(Canvas, apPlain, True);
      if Main then Canvas.Font.Color := FColorUserText else Canvas.Font.Color := FColorText;
      Canvas.Brush.Style := bsClear;
      S := Item.Buttons[K];
      Canvas.TextRect(R, Max(R.Left + P(4), (R.Left + R.Right - Canvas.TextWidth(S)) div 2),
        (R.Top + R.Bottom - Canvas.TextHeight(S)) div 2, S);
    end;
    if Item.Kind = cikWait then
      for K := 0 to 2 do
      begin
        Canvas.Brush.Style := bsSolid;
        if K = FDots then Canvas.Brush.Color := FColorUser else Canvas.Brush.Color := FColorBorder;
        Canvas.Pen.Color := Canvas.Brush.Color;
        X0 := Body.Left + P(PAD) + K * P(10); R0 := Y0 + P(11) + LineH div 2 - P(3);
        Canvas.Ellipse(X0, R0, X0 + P(7), R0 + P(7));
      end;
  end;
end;

procedure TAIChatView.Paint;
var I: Integer; R: TRect;
begin
  Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorBackground;
  Canvas.FillRect(ClientRect);
  for I := 0 to High(FBoxes) do
  begin
    if FBoxes[I].Top - FScrollY > ClientHeight then Break;
    if FBoxes[I].Top + FBoxes[I].Height - FScrollY < 0 then Continue;
    PaintBox(I);
  end;
  if FNewBelow then
  begin
    R := NewPillRect;
    Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorUser; Canvas.Pen.Color := FColorUser;
    Canvas.RoundRect(R.Left, R.Top, R.Right, R.Bottom, P(30), P(30));
    PartFont(Canvas, apPlain, True); Canvas.Font.Color := FColorUserText; Canvas.Brush.Style := bsClear;
    Canvas.TextOut(R.Left + P(14), (R.Top + R.Bottom - Canvas.TextHeight('A')) div 2, FNewText + '  ↓');
  end;
  if Focused and (FFocusItem < 0) then
  begin
    Canvas.Brush.Style := bsClear; Canvas.Pen.Color := FColorUser; Canvas.Pen.Width := 1; Canvas.Pen.Style := psDot;
    Canvas.Rectangle(1, 1, ViewWidth - 1, ClientHeight - 1);
    Canvas.Pen.Style := psSolid;
  end;
end;

procedure TAIChatView.Resize;
begin
  inherited Resize;
  if (FBar = nil) or (FMeasure = nil) then Exit;
  if FLaidWidth <> ViewWidth then LayoutAll else SetScrollY(IfThen(FNewBelow or (FScrollY < MaxScroll), FScrollY, MaxScroll));
end;

procedure TAIChatView.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TAIChatView.DoExit;
begin
  inherited DoExit;
  FFocusItem := -1; FFocusButton := -1;
  Invalidate;
end;

{ ---------------- mouse e teclado ---------------- }

procedure TAIChatView.HitTest(X, Y: Integer; out AItem, AButton, AImage: Integer; out ALink: Boolean);
var I, K: Integer; Pt: TPoint;
begin
  AItem := -1; AButton := -1; AImage := -1; ALink := False;
  for I := 0 to High(FBoxes) do
  begin
    Pt := Point(X, Y + FScrollY - FBoxes[I].Top);
    if (Pt.Y < 0) or (Pt.Y >= FBoxes[I].Height) then Continue;
    AItem := I;
    for K := 0 to High(FBoxes[I].Buttons) do if PtInRect(FBoxes[I].Buttons[K], Pt) then AButton := K;
    for K := 0 to High(FBoxes[I].Images) do if PtInRect(FBoxes[I].Images[K], Pt) then AImage := K;
    for K := 0 to High(FBoxes[I].Frags) do
      with FBoxes[I].Frags[K] do
        if (Part = apLink) and (Pt.Y >= Y) and (Pt.Y < Y + FBoxes[I].LineH + P(4)) and (Pt.X >= X) and
          (Pt.X <= X + WordWidth(Copy(FBoxes[I].Plain, Start, Len), apLink, False)) then ALink := True;
    Exit;
  end;
end;

procedure TAIChatView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var I, B, M: Integer; L: Boolean;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then SetFocus;
  if Button <> mbLeft then Exit;
  FMoved := False;
  if FNewBelow and PtInRect(NewPillRect, Point(X, Y)) then Exit;
  HitTest(X, Y, I, B, M, L);
  if (B >= 0) or (M >= 0) or L then Exit;
  FSelecting := True;
  if not (ssShift in Shift) or (FSelA.Item < 0) then FSelA := SpotAt(X, Y);
  FSelB := SpotAt(X, Y);
  Invalidate;
end;

procedure TAIChatView.MouseMove(Shift: TShiftState; X, Y: Integer);
var I, B, M: Integer; L: Boolean;
begin
  inherited MouseMove(Shift, X, Y);
  if FSelecting then
  begin
    FMoved := True;
    if Y < 0 then SetScrollY(FScrollY - P(20)) else if Y > ClientHeight then SetScrollY(FScrollY + P(20));
    FSelB := SpotAt(X, Y);
    Invalidate;
    Exit;
  end;
  HitTest(X, Y, I, B, M, L);
  if (B >= 0) or (M >= 0) or L or (FNewBelow and PtInRect(NewPillRect, Point(X, Y))) then Cursor := crHandPoint
  else if I >= 0 then Cursor := crIBeam else Cursor := crDefault;
  if (I <> FHotItem) or (B <> FHotButton) then begin FHotItem := I; FHotButton := B; Invalidate; end;
end;

procedure TAIChatView.MouseLeave;
begin
  inherited MouseLeave;
  if FHotButton >= 0 then begin FHotItem := -1; FHotButton := -1; Invalidate; end;
end;

procedure TAIChatView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var I, B, M: Integer; L: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  if FSelecting then
  begin
    FSelecting := False;
    if not FMoved and not (ssShift in Shift) then ClearSelection;
    Exit;
  end;
  if FNewBelow and PtInRect(NewPillRect, Point(X, Y)) then begin ScrollToEnd; Exit; end;
  HitTest(X, Y, I, B, M, L);
  if B >= 0 then begin FFocusItem := I; FFocusButton := B; PressButton(I, B); end
  else if L then PressButton(I, Length(FBoxes[I].Buttons))
  else if (M >= 0) and Assigned(FOnImage) then FOnImage(Self, I, M);
end;

function TAIChatView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  Result := True;
  SetScrollY(FScrollY - Sign(WheelDelta) * P(60));
end;

procedure TAIChatView.KeyDown(var Key: Word; Shift: TShiftState);
var I, B, N: Integer;
begin
  inherited KeyDown(Key, Shift);
  I := FFocusItem; B := FFocusButton;
  if ssCtrl in Shift then
  begin
    case Key of
      VK_C, VK_INSERT: CopySelection;
      VK_A: SelectAll;
      VK_HOME: SetScrollY(0);
      VK_END: ScrollToEnd;
      else Exit;
    end;
    Key := 0;
    Exit;
  end;
  case Key of
    VK_UP: SetScrollY(FScrollY - P(40));
    VK_DOWN: SetScrollY(FScrollY + P(40));
    VK_PRIOR: SetScrollY(FScrollY - ClientHeight + P(40));
    VK_NEXT: SetScrollY(FScrollY + ClientHeight - P(40));
    VK_HOME: SetScrollY(0);
    VK_END: ScrollToEnd;
    VK_LEFT: MoveFocus(-1);
    VK_RIGHT: MoveFocus(1);
    VK_TAB:
      begin
        if ssShift in Shift then MoveFocus(-1) else MoveFocus(1);
        if (I = FFocusItem) and (B = FFocusButton) then Exit;     { acabou: o Tab segue para o proximo controle }
      end;
    VK_RETURN, VK_SPACE: if I >= 0 then PressButton(I, B) else Exit;
    VK_1..VK_6, VK_NUMPAD1..VK_NUMPAD6:
      begin
        if I < 0 then Exit;
        if Key >= VK_NUMPAD1 then N := Key - VK_NUMPAD1 else N := Key - VK_1;
        if N < Length(FBoxes[I].Buttons) then PressButton(I, N) else Exit;
      end;
    else Exit;
  end;
  Key := 0;
end;

initialization
  {$I aichatview_icon.lrs}

end.
