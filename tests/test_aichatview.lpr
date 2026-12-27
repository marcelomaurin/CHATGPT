program test_aichatview;

{ TAIChatView e TAIStepBar numa janela: quebra de texto, negrito, cartoes,
  selecao e copia, rolagem que respeita quem le, teclado e 2.000 falas.
  Opcional: --shot <arquivo.png>. Linux: xvfb-run -a ./test_aichatview }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cthreads, clocale,{$ENDIF}
  Interfaces, Classes, SysUtils, Types, Math, Forms, Controls, Graphics, LCLType, aichatview, aistepbar;

type
  TSink = class
    Button, Link, Image, Step: string;
    procedure OnButton(Sender: TObject; AItem, AButton: Integer);
    procedure OnLink(Sender: TObject; AItem: Integer);
    procedure OnImage(Sender: TObject; AItem, AImage: Integer);
    procedure OnStep(Sender: TObject; AStep: Integer);
  end;

  { chega aos metodos protegidos }
  TView = class(TAIChatView);
  TBar = class(TAIStepBar);

var
  Passed, Failed: Integer;
  F: TForm;
  V: TAIChatView;
  B: TAIStepBar;
  K: TSink;
  Pic: TBitmap;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure TSink.OnButton(Sender: TObject; AItem, AButton: Integer);
begin Button := V.Item(AItem).Id + ':' + IntToStr(AButton); end;
procedure TSink.OnLink(Sender: TObject; AItem: Integer);
begin Link := V.Item(AItem).Id; end;
procedure TSink.OnImage(Sender: TObject; AItem, AImage: Integer);
begin Image := V.Item(AItem).Id + ':' + IntToStr(AImage); end;
procedure TSink.OnStep(Sender: TObject; AStep: Integer);
begin Step := IntToStr(AStep); end;

procedure Pump;
var I: Integer;
begin
  for I := 1 to 4 do begin Application.ProcessMessages; Sleep(5); end;
end;

procedure Press(AKey: Word; AShift: TShiftState = []);
var Key: Word;
begin
  Key := AKey;
  TView(V).KeyDown(Key, AShift);
end;

procedure ClickAt(X, Y: Integer);
begin
  TView(V).MouseDown(mbLeft, [ssLeft], X, Y);
  TView(V).MouseUp(mbLeft, [], X, Y);
end;

procedure Add(var A: TAIChatItems; const M: TAIChatItem);
begin
  SetLength(A, Length(A) + 1); A[High(A)] := M;
end;

function Talk: TAIChatItems;
var M: TAIChatItem;
begin
  Result := nil;
  Add(Result, AIChatItem(cikDay, 'dia', '27 de dezembro'));
  Add(Result, AIChatItem(cikUser, 'u1', 'Quero um braço que pegue uma tampinha e coloque numa caixa.'));
  Add(Result, AIChatItem(cikAssistant, 'a1', 'Entendi: pegar uma tampinha num lugar fixo e soltar dentro de uma caixa. Separei três tipos que fazem isso. **Qual chega mais perto do que você imagina?**'));
  M := AIChatItem(cikCard, 'c1', ''); M.Title := 'Escolha um tipo';
  SetLength(M.Images, 3);
  M.Images[0].Picture := Pic; M.Images[0].Caption := 'Articulado'; M.Images[0].Detail := '2 juntas e garra';
  M.Images[1].Picture := Pic; M.Images[1].Caption := 'Articulado curto';
  M.Images[2].Picture := nil; M.Images[2].Caption := 'Pórtico';
  M.Detail := 'Desenhos ilustrativos: valem pela ideia, não pelas medidas.';
  M.Buttons := ['É este', 'Parecido, mas...', 'Nenhum destes']; M.MainButton := True;
  Add(Result, M);
  M := AIChatItem(cikNote, 'n1', 'Anotado: alcance 200 mm.'); M.Link := 'Corrigir'; Add(Result, M);
  M := AIChatItem(cikCard, 'd1', 'Alargar refaz 1 peça. Trocar atrasa até chegar o novo.'); M.Accent := clOlive; M.Badge := 'MultiCAD, T-0003';
  M.Title := 'Usamos o servo comprado ou trocamos o servo?';
  M.Rows := ['Saída'#9'Prazo'#9'Custo', 'Alargar'#9'1 dia'#9'R$ 0', 'Trocar'#9'6 dias'#9'R$ 40'];
  M.Buttons := ['Alargar as peças', 'Trocar o servo', 'Quero falar sobre isso']; M.MainButton := True;
  Add(Result, M);
  M := AIChatItem(cikCard, 'd0', ''); M.Closed := True; M.Title := 'D-0004: usar PETG'; M.Link := 'Ver / Mudar'; Add(Result, M);
  M := AIChatItem(cikFail, 'f1', 'A IA pediu para esperar um pouco. Sua mensagem está guardada.'); M.Buttons := ['Tentar de novo']; Add(Result, M);
  Add(Result, AIChatItem(cikWait, 'w1', 'Lendo a sua resposta  (6 s)'));
end;

procedure TestLayout;
var A: TAIChatItems; I, H0: Integer; R, Q: TRect;
begin
  A := Talk;
  V.SetItems(A); Pump;
  Check((V.Count = 9) and V.AtEnd, 'conversa abre no fim');
  for I := 1 to V.Count - 1 do
    Check(V.ItemRect(I).Top >= V.ItemRect(I - 1).Bottom, 'itens nao se cobrem: ' + V.Item(I).Id);
  for I := 0 to V.Count - 1 do
    Check(V.ItemRect(I).Bottom > V.ItemRect(I).Top + 10, 'item com altura: ' + V.Item(I).Id);
  for I := 0 to 2 do
  begin
    R := V.ButtonRect(3, I); Q := V.BubbleRect(3);
    Check((R.Left > Q.Left) and (R.Right < Q.Right), 'botao dentro da caixa, na largura');
    Check((R.Top > Q.Top) and (R.Bottom < Q.Bottom) and (R.Bottom - R.Top >= 34), 'botao dentro do cartao, com 34 px');
  end;
  Check((V.BubbleRect(1).Right > V.BubbleRect(2).Right) and (V.BubbleRect(1).Left > V.BubbleRect(2).Left), 'pessoa a direita, assistente a esquerda');
  Check(V.ButtonRect(3, 1).Left > V.ButtonRect(3, 0).Right, 'botoes lado a lado quando cabem');
  H0 := V.ItemRect(2).Bottom - V.ItemRect(2).Top;
  V.Width := 336; Pump;
  Check(V.ButtonRect(3, 1).Top > V.ButtonRect(3, 0).Bottom, 'um embaixo do outro no painel estreito');
  Check(V.ItemRect(2).Bottom - V.ItemRect(2).Top > H0, 'texto quebra mais na largura menor');
  Check(V.AtEnd, 'continua no fim depois de mudar a largura');
  for I := 0 to 2 do Check(V.ButtonRect(5, I).Right <= 336, 'nada passa da borda');
  V.ScalePct := 150; Pump;
  Check(V.ButtonRect(3, 0).Bottom - V.ButtonRect(3, 0).Top = 51, 'escala de 150%');
  V.ScalePct := 100; V.Width := 760; Pump;
end;

procedure TestSelection;
var R: TRect; S: string;
begin
  V.SelectAll; S := V.SelectedText;
  Check(Pos('**', S) = 0, 'copia sem os sinais de negrito');
  Check((Pos('Quero um braço', S) > 0) and (Pos('Entendi: pegar uma tampinha', S) > 0) and (Pos('Qual chega mais perto do que você imagina?', S) > 0), 'texto inteiro, com acentos e sem quebras no meio');
  Check(Pos('Alargar'#9'1 dia'#9'R$ 0', S) > 0, 'tabela copiada com tabulacao');
  V.ClearSelection; Check(V.SelectedText = '', 'sem selecao');
  { arrasta da fala da pessoa ate a do assistente }
  V.ScrollY := 0; Pump;
  R := V.ItemRect(1);
  TView(V).MouseDown(mbLeft, [ssLeft], R.Right - 20 - 60, R.Top + 18);
  R := V.ItemRect(2);
  TView(V).MouseMove([ssLeft], R.Left + 90, R.Top + 18);
  TView(V).MouseUp(mbLeft, [], R.Left + 90, R.Top + 18);
  S := V.SelectedText;
  Check((S <> '') and (Pos(LineEnding, S) > 0) and (Pos('Entendi', S) > 0), 'selecao atravessa duas falas: ' + S);
  ClickAt(30, R.Top + 18);
  Check(V.SelectedText = '', 'um clique limpa a selecao');
end;

procedure TestScroll;
var A: TAIChatItems; I, Y: Integer; Long: string;
begin
  A := nil;
  for I := 1 to 30 do Add(A, AIChatItem(TAIChatItemKind(I mod 2), 'm' + IntToStr(I), 'Fala número ' + IntToStr(I) + ' com algum texto para ocupar a linha.'));
  V.Clear; V.SetItems(A); Pump;
  Check(V.AtEnd, 'no fim');
  Add(A, AIChatItem(cikAssistant, 'novo1', 'Curta.'));
  V.SetItems(A);
  Check(V.AtEnd and not V.NewBelow, 'quem estava no fim acompanha');
  V.ScrollToItem(5); Y := V.ItemRect(5).Top;
  Add(A, AIChatItem(cikAssistant, 'novo2', 'Outra.'));
  V.SetItems(A);
  Check((V.ItemRect(5).Top = Y) and V.NewBelow, 'quem le mais acima nao e puxado, e e avisado');
  A[2].Text := StringReplace(StringOfChar('x', 60), 'x', 'palavra ', [rfReplaceAll]);
  V.SetItems(A);
  Check(V.ItemRect(5).Top = Y, 'mudanca acima nao desloca a leitura');
  Pump;
  Press(VK_END);
  Check(V.AtEnd and not V.NewBelow, 'End leva ao fim e apaga o aviso');
  Long := '';
  for I := 1 to 80 do Long := Long + 'Linha ' + IntToStr(I) + #10;
  Add(A, AIChatItem(cikAssistant, 'longa', Long));
  V.SetItems(A);
  I := V.IndexOfId('longa');
  Check((V.ItemRect(I).Top >= 0) and (V.ItemRect(I).Top < 40) and not V.AtEnd, 'resposta comprida aparece pelo comeco');
end;

procedure TestKeyboard;
begin
  V.Clear; V.SetItems(Talk); Pump;
  K.Button := ''; K.Link := '';
  Press(VK_TAB);
  Check((V.FocusedItem = V.IndexOfId('f1')) and (V.FocusedButton = 0), 'Tab comeca pelo cartao mais novo');
  Press(VK_LEFT); Press(VK_RETURN);
  Check(K.Link = 'd0', 'seta para tras chega ao link do cartao respondido: ' + K.Link);
  Press(VK_LEFT); Press(VK_SPACE);
  Check(K.Button = 'd1:2', 'espaco aciona: ' + K.Button);
  Press(VK_1);
  Check(K.Button = 'd1:0', 'tecla 1 escolhe a primeira opcao: ' + K.Button);
  Check(V.ItemVisible(V.FocusedItem), 'o foco fica visivel');
  Press(VK_HOME); Check(V.ScrollY = 0, 'Home');
  Press(VK_NEXT); Check(V.ScrollY > 0, 'PgDn');
end;

procedure TestMouse;
var R: TRect; I: Integer;
begin
  I := V.IndexOfId('c1'); V.ScrollToItem(I); Pump;
  R := V.ButtonRect(I, 1); ClickAt((R.Left + R.Right) div 2, (R.Top + R.Bottom) div 2);
  Check(K.Button = 'c1:1', 'clique no botao: ' + K.Button);
  R := V.ItemRect(I); ClickAt(R.Left + 60, R.Top + 80);
  Check(K.Image = 'c1:0', 'clique na imagem: ' + K.Image);
end;

procedure TestMany;
var A: TAIChatItems; I, N: Integer; T: QWord; Worst: QWord;
begin
  A := nil; SetLength(A, 2000);
  for I := 0 to 1999 do
    A[I] := AIChatItem(TAIChatItemKind(I mod 2), 'm' + IntToStr(I), Format('Fala %d: o braço pega a tampinha %d, gira %d graus e solta na caixa **sem deixar cair**, e depois volta.', [I, I * 7, I mod 360]));
  V.Clear;
  T := GetTickCount64;
  V.SetItems(A); V.Repaint; Application.ProcessMessages;
  T := GetTickCount64 - T;
  Check(T < 1000, Format('2.000 falas abrem em menos de 1 s: %d ms', [T]));
  Writeln('  2.000 falas: ', T, ' ms');
  Worst := 0; N := 0;
  while (V.ScrollY > 0) and (N < 150) do
  begin
    T := GetTickCount64;
    V.ScrollY := V.ScrollY - 137; V.Repaint; Application.ProcessMessages;
    Worst := Max(Worst, GetTickCount64 - T); Inc(N);
  end;
  Check(Worst < 100, Format('rolar nao engasga: %d ms no pior passo', [Worst]));
  T := GetTickCount64;
  SetLength(A, 2001); A[2000] := AIChatItem(cikAssistant, 'fim', 'Mais uma.');
  V.SetItems(A);
  Check(GetTickCount64 - T < 150, Format('uma fala nova nao refaz as outras: %d ms', [GetTickCount64 - T]));
end;

procedure TestSteps;
var Key: Word; R: TRect;
begin
  B.Add('Entender', assDone); B.Add('Documentar', assDone); B.Add('Aprovar', assSkipped, 'Aprovação dispensada');
  B.Add('Produzir', assWaiting); B.Add('Pronto', assFuture, 'Falta terminar as tarefas');
  Pump;
  Check(B.Count = 5, 'cinco fases');
  Check((B.StepRect(4).Left > B.StepRect(3).Right) and (B.StepRect(4).Right < B.Width), 'fases em linha');
  R := B.StepRect(4); TBar(B).MouseUp(mbLeft, [], R.Left + 5, 20);
  Check(K.Step = '4', 'clique na fase: ' + K.Step);
  B.SetFocus; Pump;
  Key := VK_LEFT; TBar(B).KeyDown(Key, []); Key := VK_RETURN; TBar(B).KeyDown(Key, []);
  Check(K.Step = '2', 'teclado: comeca na atual e anda: ' + K.Step);
  B.Align := alNone; B.Width := 300; Pump;
  Check((B.StepRect(0).Right - B.StepRect(0).Left < 30) and (B.StepRect(3).Right - B.StepRect(3).Left > 40), 'estreita: so o nome da atual');
  B.Align := alTop;
end;

var I: Integer; Shot: TBitmap; Png: TPortableNetworkGraphic;
begin
  K := TSink.Create;
  Pic := TBitmap.Create; Pic.SetSize(120, 80); Pic.Canvas.Brush.Color := clSkyBlue; Pic.Canvas.FillRect(0, 0, 120, 80);
  Pic.Canvas.Pen.Width := 6; Pic.Canvas.Line(20, 70, 50, 30); Pic.Canvas.Line(50, 30, 100, 40);
  Application.Initialize;
  F := TForm.CreateNew(nil); F.SetBounds(0, 0, 760, 620); F.Font.Size := 10;
  B := TAIStepBar.Create(F); B.Parent := F; B.Align := alTop; B.Height := 46; B.OnStep := @K.OnStep;
  V := TAIChatView.Create(F); V.Parent := F; V.SetBounds(0, 46, 760, 574);
  V.OnButton := @K.OnButton; V.OnLink := @K.OnLink; V.OnImage := @K.OnImage;
  F.Show; Pump;
  TestSteps;
  V.SetFocus; Pump;
  TestLayout;
  TestSelection;
  TestKeyboard;
  TestMouse;
  for I := 1 to ParamCount - 1 do
    if ParamStr(I) = '--shot' then
    begin
      V.Clear; V.SetItems(Talk); V.ScrollY := 0; Pump;
      Shot := F.GetFormImage; Png := TPortableNetworkGraphic.Create;
      Png.Assign(Shot); Png.SaveToFile(ParamStr(I + 1)); Png.Free; Shot.Free;
    end;
  TestScroll;
  TestMany;
  F.Free; Pic.Free; K.Free;
  if Failed = 0 then Writeln(Format('PASS: %d checks', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d', [Failed, Passed + Failed])); Halt(1); end;
end.
