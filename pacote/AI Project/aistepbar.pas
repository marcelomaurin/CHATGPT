unit aistepbar;

{ Lazarus AI Suite - AI Project
  TAIStepBar: barra de fases. Cada passo tem numero, nome, estado e uma dica.

  Feito: verde com o sinal de certo. Atual: cor principal, nome em negrito.
  Esperando a pessoa: laranja. Futuro: contorno cinza. Dispensado: um traco.
  Estreita, mostra so o nome do passo atual. Teclado: setas, Enter e espaco. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Types, Controls, Graphics, LCLType, LResources;

type
  TAIStepState = (assFuture, assCurrent, assWaiting, assDone, assSkipped);

  TAIStep = record
    Caption, Hint: string;
    State: TAIStepState;
  end;

  TAIStepEvent = procedure(Sender: TObject; AStep: Integer) of object;

  TAIStepBar = class(TCustomControl)
  private
    FSteps: array of TAIStep;
    FRects: array of TRect;
    FFocusStep, FScalePct: Integer;
    FColorBackground, FColorText, FColorMuted, FColorCurrent, FColorDone, FColorWaiting, FColorLine: TColor;
    FOnStep: TAIStepEvent;
    function P(N: Integer): Integer;
    procedure SetScalePct(AValue: Integer);
    procedure Measure;
    procedure StartFocus;
    procedure Glyph(X, Y, D: Integer; AState: TAIStepState; ANumber: Integer);
  protected
    procedure Paint; override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Clear;
    function Add(const ACaption: string; AState: TAIStepState; const AHint: string = ''): Integer;
    function Count: Integer;
    function Step(I: Integer): TAIStep;
    procedure SetState(I: Integer; AState: TAIStepState; const AHint: string);
    procedure SetCaption(I: Integer; const ACaption: string);
    { -1 = nenhum passo em X }
    function StepAt(X, Y: Integer): Integer;
    function StepRect(I: Integer): TRect;
    property FocusedStep: Integer read FFocusStep;
  published
    property Align;
    property Anchors;
    property Font;
    property ParentFont;
    property TabStop default True;
    property ScalePct: Integer read FScalePct write SetScalePct default 100;
    property ColorBackground: TColor read FColorBackground write FColorBackground;
    property ColorText: TColor read FColorText write FColorText;
    property ColorMuted: TColor read FColorMuted write FColorMuted;
    property ColorCurrent: TColor read FColorCurrent write FColorCurrent;
    property ColorDone: TColor read FColorDone write FColorDone;
    property ColorWaiting: TColor read FColorWaiting write FColorWaiting;
    property ColorLine: TColor read FColorLine write FColorLine;
    property OnStep: TAIStepEvent read FOnStep write FOnStep;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AI Project', [TAIStepBar]);
end;

constructor TAIStepBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  SetInitialBounds(0, 0, 640, 46);
  TabStop := True; DoubleBuffered := True;
  FScalePct := 100; FFocusStep := -1;
  FColorBackground := clWhite; FColorText := RGBToColor(15, 23, 42); FColorMuted := RGBToColor(100, 116, 139);
  FColorCurrent := RGBToColor(37, 99, 235); FColorDone := RGBToColor(22, 163, 74);
  FColorWaiting := RGBToColor(217, 119, 6); FColorLine := RGBToColor(203, 213, 225);
end;

function TAIStepBar.P(N: Integer): Integer;
begin
  Result := MulDiv(N, FScalePct, 100);
end;

procedure TAIStepBar.SetScalePct(AValue: Integer);
begin
  if AValue >= 50 then FScalePct := AValue;
  Invalidate;
end;

procedure TAIStepBar.Clear;
begin
  FSteps := nil; FRects := nil; FFocusStep := -1;
  Invalidate;
end;

function TAIStepBar.Add(const ACaption: string; AState: TAIStepState; const AHint: string): Integer;
begin
  Result := Length(FSteps);
  SetLength(FSteps, Result + 1);
  FSteps[Result].Caption := ACaption; FSteps[Result].State := AState; FSteps[Result].Hint := AHint;
  Invalidate;
end;

function TAIStepBar.Count: Integer;
begin
  Result := Length(FSteps);
end;

function TAIStepBar.Step(I: Integer): TAIStep;
begin
  if (I < 0) or (I > High(FSteps)) then raise EListError.CreateFmt('indice de passo invalido: %d', [I]);
  Result := FSteps[I];
end;

procedure TAIStepBar.SetState(I: Integer; AState: TAIStepState; const AHint: string);
begin
  if (I < 0) or (I > High(FSteps)) then Exit;
  FSteps[I].State := AState; FSteps[I].Hint := AHint;
  Invalidate;
end;

procedure TAIStepBar.SetCaption(I: Integer; const ACaption: string);
begin
  if (I < 0) or (I > High(FSteps)) then Exit;
  FSteps[I].Caption := ACaption;
  Invalidate;
end;

procedure TAIStepBar.Measure;
var I, X, W, D, Line: Integer; Names: Boolean; Total: Integer;
begin
  SetLength(FRects, Length(FSteps));
  D := P(22);
  Canvas.Font.Assign(Font); Canvas.Font.Style := [fsBold];
  Total := P(48); 
  for I := 0 to High(FSteps) do Inc(Total, D + P(7) + Canvas.TextWidth(FSteps[I].Caption) + P(20 + 28));
  Names := Total <= ClientWidth;
  if Names then Line := P(28) else Line := P(12);
  X := P(24);
  for I := 0 to High(FSteps) do
  begin
    W := D;
    if Names or (FSteps[I].State in [assCurrent, assWaiting]) then Inc(W, P(7) + Canvas.TextWidth(FSteps[I].Caption));
    FRects[I] := Rect(X, (ClientHeight - P(34)) div 2, X + W, (ClientHeight + P(34)) div 2);
    Inc(X, W + P(20) + Line);
  end;
end;

{ sinais desenhados com linhas: nao dependem da fonte }
procedure TAIStepBar.Glyph(X, Y, D: Integer; AState: TAIStepState; ANumber: Integer);
var C: TColor; S: string;
begin
  case AState of
    assDone: C := FColorDone;
    assCurrent: C := FColorCurrent;
    assWaiting: C := FColorWaiting;
    else C := FColorLine;
  end;
  Canvas.Pen.Width := Max(1, P(2)); Canvas.Pen.Color := C; Canvas.Brush.Style := bsSolid;
  if AState in [assFuture, assSkipped] then Canvas.Brush.Color := FColorBackground else Canvas.Brush.Color := C;
  Canvas.Ellipse(X, Y, X + D, Y + D);
  if AState = assDone then
  begin
    Canvas.Pen.Color := clWhite;
    Canvas.Line(X + D * 30 div 100, Y + D * 52 div 100, X + D * 45 div 100, Y + D * 66 div 100);
    Canvas.Line(X + D * 45 div 100, Y + D * 66 div 100, X + D * 70 div 100, Y + D * 36 div 100);
  end
  else if AState = assSkipped then
  begin
    Canvas.Pen.Color := FColorMuted;
    Canvas.Line(X + D * 30 div 100, Y + D div 2, X + D * 72 div 100, Y + D div 2);
  end
  else
  begin
    S := IntToStr(ANumber);
    Canvas.Font.Assign(Font); Canvas.Font.Style := [fsBold]; Canvas.Font.Size := 8;
    if AState = assFuture then Canvas.Font.Color := FColorMuted else Canvas.Font.Color := clWhite;
    Canvas.Brush.Style := bsClear;
    Canvas.TextOut(X + (D - Canvas.TextWidth(S)) div 2, Y + (D - Canvas.TextHeight(S)) div 2, S);
  end;
  Canvas.Pen.Width := 1;
end;

procedure TAIStepBar.Paint;
var I, D, Y: Integer; R: TRect;
begin
  Measure;
  Canvas.Brush.Style := bsSolid; Canvas.Brush.Color := FColorBackground;
  Canvas.FillRect(ClientRect);
  D := P(22); Y := (ClientHeight - D) div 2;
  Canvas.Pen.Style := psSolid;
  for I := 0 to High(FSteps) do
  begin
    R := FRects[I];
    if I < High(FSteps) then
    begin
      Canvas.Pen.Color := FColorLine; Canvas.Pen.Width := Max(1, P(2));
      Canvas.Line(R.Right + P(10), ClientHeight div 2, FRects[I + 1].Left - P(10), ClientHeight div 2);
      Canvas.Pen.Width := 1;
    end;
    Glyph(R.Left, Y, D, FSteps[I].State, I + 1);
    if R.Right - R.Left > D then
    begin
      Canvas.Font.Assign(Font);
      if FSteps[I].State in [assCurrent, assWaiting] then begin Canvas.Font.Style := [fsBold]; Canvas.Font.Color := FColorText; end
      else begin Canvas.Font.Style := []; Canvas.Font.Color := FColorMuted; end;
      Canvas.Brush.Style := bsClear;
      Canvas.TextOut(R.Left + D + P(7), (ClientHeight - Canvas.TextHeight('Ag')) div 2, FSteps[I].Caption);
    end;
    if Focused and (FFocusStep = I) then
    begin
      Canvas.Brush.Style := bsClear; Canvas.Pen.Color := FColorCurrent; Canvas.Pen.Style := psDot;
      Canvas.Rectangle(R.Left - P(5), R.Top + P(2), R.Right + P(5), R.Bottom - P(2));
      Canvas.Pen.Style := psSolid;
    end;
  end;
end;

function TAIStepBar.StepRect(I: Integer): TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if not HandleAllocated then Exit;
  Measure;
  if (I >= 0) and (I <= High(FRects)) then Result := FRects[I];
end;

function TAIStepBar.StepAt(X, Y: Integer): Integer;
var I: Integer;
begin
  Result := -1;
  for I := 0 to High(FRects) do
    if (X >= FRects[I].Left - P(5)) and (X <= FRects[I].Right + P(5)) and (Y >= 0) and (Y < ClientHeight) then Exit(I);
end;

{ o foco comeca na fase atual }
procedure TAIStepBar.StartFocus;
var I: Integer;
begin
  if (FFocusStep >= 0) or (Length(FSteps) = 0) then Exit;
  FFocusStep := 0;
  for I := 0 to High(FSteps) do if FSteps[I].State in [assCurrent, assWaiting] then FFocusStep := I;
end;

procedure TAIStepBar.DoEnter;
begin
  inherited DoEnter;
  StartFocus;
  Invalidate;
end;

procedure TAIStepBar.DoExit;
begin
  inherited DoExit;
  FFocusStep := -1;
  Invalidate;
end;

procedure TAIStepBar.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if (Length(FSteps) = 0) or (Shift <> []) then Exit;
  StartFocus;
  case Key of
    VK_LEFT: FFocusStep := Max(0, FFocusStep - 1);
    VK_RIGHT: FFocusStep := Min(High(FSteps), FFocusStep + 1);
    VK_HOME: FFocusStep := 0;
    VK_END: FFocusStep := High(FSteps);
    VK_RETURN, VK_SPACE: if (FFocusStep >= 0) and Assigned(FOnStep) then FOnStep(Self, FFocusStep);
    else Exit;
  end;
  Key := 0;
  Invalidate;
end;

procedure TAIStepBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var I: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  I := StepAt(X, Y);
  if I >= 0 then begin Cursor := crHandPoint; Hint := FSteps[I].Hint; end
  else begin Cursor := crDefault; Hint := ''; end;
  ShowHint := Hint <> '';
end;

procedure TAIStepBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var I: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  I := StepAt(X, Y);
  if (I >= 0) and Assigned(FOnStep) then FOnStep(Self, I);
end;

initialization
  {$I aistepbar_icon.lrs}

end.
