program test_aidocview;

{ TAIDocView numa janela: folha, indice, tabela, imagem, acoes, avisos,
  comparacao, teclado e documento comprido.
  Opcional: --shot <prefixo>. Linux: xvfb-run -a ./test_aidocview }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cthreads, clocale,{$ENDIF}
  Interfaces, Classes, SysUtils, Types, Math, Forms, Controls, Graphics, LCLType, aidocversions, aidocview;

type
  TSink = class
    Talk, Origin, Note: string;
    procedure OnTalk(Sender: TObject; I: Integer);
    procedure OnOrigin(Sender: TObject; I: Integer);
    procedure OnNote(Sender: TObject; const AChapter: string);
    procedure OnNote2(Sender: TObject; const AChapter: string);
    procedure OnPicture(Sender: TObject; const B: TAIDocBlock; out APicture: TGraphic);
  end;
  TView = class(TAIDocView);

var
  Passed, Failed: Integer;
  F: TForm; V: TAIDocView; K: TSink; Pic: TBitmap; ShotPrefix: string;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

procedure TSink.OnTalk(Sender: TObject; I: Integer); begin Talk := V.PieceText(I); end;
procedure TSink.OnOrigin(Sender: TObject; I: Integer); begin Origin := V.PieceRef(I); end;
procedure TSink.OnNote(Sender: TObject; const AChapter: string); begin Note := AChapter; end;
procedure TSink.OnNote2(Sender: TObject; const AChapter: string); begin Note := '2 ' + AChapter; end;
procedure TSink.OnPicture(Sender: TObject; const B: TAIDocBlock; out APicture: TGraphic); begin APicture := Pic; end;

procedure Pump;
var I: Integer;
begin
  for I := 1 to 4 do begin Application.ProcessMessages; Sleep(5); end;
end;

procedure Shot(const AName: string);
var B: TBitmap; P: TPortableNetworkGraphic;
begin
  if ShotPrefix = '' then Exit;
  B := TBitmap.Create; P := TPortableNetworkGraphic.Create;
  try
    B.SetSize(V.Width, V.Height); V.PaintTo(B.Canvas, 0, 0); P.Assign(B); P.SaveToFile(ShotPrefix + AName + '.png');
  finally P.Free; B.Free; end;
end;

function Doc(const ASize: string; ALong: Integer): TAIDocChapters;
var B: TAIDocBlock; I: Integer;
begin
  Result := nil; SetLength(Result, 3);
  Result[0].Id := 'what'; Result[0].Title := '1. O que é';
  AIDocAdd(Result[0], AIDocText('Braço de mesa que pega uma tampinha de 5 g num ponto fixo e solta numa caixa a ' + ASize + ', sem ajuda da pessoa. ' +
    'Quando não pega, tenta mais uma vez; se falhar de novo, para e acende o aviso.', 'purpose'));
  Result[1].Id := 'req'; Result[1].Title := '3. Requisitos';
  B := AIDocTable('ID'#9'Requisito'#9'Como conferir'#9'Origem');
  AIDocRow(B, ['RQ-01', 'Levantar peça de até 5 g com o braço esticado, sem que a garra abra no caminho nem a base saia do lugar', '10 ciclos seguidos sem deixar cair', 'Conversa, 27/12'], 'RQ-01');
  AIDocRow(B, ['RQ-02', 'Alcance de ' + ASize + ' a partir da base', 'Régua, da base ao centro da garra', 'Conversa, 27/12'], 'RQ-02');
  for I := 1 to ALong do AIDocRow(B, ['RQ-' + IntToStr(I + 2), 'Requisito número ' + IntToStr(I), 'Olhar', ''], '');
  AIDocAdd(Result[1], B);
  Result[2].Id := 'refs'; Result[2].Title := '5. Referências, imagens confirmadas e o que vale em cada uma delas';
  AIDocAdd(Result[2], AIDocImage('a.png', 'x', 'RF-01 Braço do vizinho. Vale a forma.', 'RF-01'));
end;

function Find(const AText: string): Integer;
begin
  for Result := 0 to V.PieceCount - 1 do if Pos(AText, V.PieceText(Result)) > 0 then Exit;
  Result := -1;
end;

procedure Click(X, Y: Integer);
begin TView(V).MouseMove([], X, Y); TView(V).MouseDown(mbLeft, [], X, Y); Pump; end;

procedure Press(AKey: Word; AShift: TShiftState = []);
var Key: Word;
begin Key := AKey; TView(V).KeyDown(Key, AShift); end;

var I, N, Y: Integer; R: TRect; T: QWord;
begin
  Passed := 0; Failed := 0; ShotPrefix := '';
  for I := 1 to ParamCount - 1 do if ParamStr(I) = '--shot' then ShotPrefix := ParamStr(I + 1);
  Application.Initialize;
  Pic := TBitmap.Create; Pic.SetSize(600, 400); Pic.Canvas.Brush.Color := clSkyBlue; Pic.Canvas.FillRect(0, 0, 600, 400);
  K := TSink.Create;
  F := TForm.CreateNew(nil); F.SetBounds(0, 0, 1100, 760);
  V := TAIDocView.Create(F); V.Parent := F; V.Align := alClient; V.Font.Size := 11;
  V.OnTalk := @K.OnTalk; V.OnOrigin := @K.OnOrigin; V.OnNote := @K.OnNote; V.OnPicture := @K.OnPicture;
  F.Show; Pump;
  Check((V.PieceCount >= 0) and (V.CurrentChapter = -1), 'vazia nao quebra');
  V.SetDoc(Doc('200 mm', 0), 'Braço para tampinhas', 'Documentação do projeto • versão 1'); Pump;
  Check(V.IndexVisibleWidth > 0, 'indice ao lado quando cabe');
  I := Find('Levantar'); R := V.PieceRect(I);
  Check((R.Right - R.Left <= 800) and (R.Left > V.IndexVisibleWidth) and (R.Bottom - R.Top > 40), 'folha com largura de leitura e linha quebrada');
  Check((V.PieceRef(I) = 'RQ-01') and (V.PieceChapter(I) = 'req'), 'cada linha sabe de onde veio');
  Shot('folha');
  { clicar no trecho so mostra; clicar na acao faz }
  TView(V).MouseMove([], R.Left + 20, R.Top + 10); Pump; Shot('acoes');
  Click(R.Left + 20, R.Top + 10);
  Check((K.Talk = '') and (K.Origin = '') and (V.FocusedPiece = I), 'clicar no trecho nao sai da leitura');
  Click(R.Right - 10, R.Bottom + 10);
  Check(Pos('Levantar', K.Talk) > 0, 'falar sobre isto: ' + K.Talk);
  Press(VK_RETURN, [ssShift]);
  Check(K.Origin = 'RQ-01', 'origem pelo teclado: ' + K.Origin);
  Press(VK_DOWN); Check(V.PieceRef(V.FocusedPiece) = 'RQ-02', 'seta anda pelos trechos');
  Press(VK_DOWN); Check(V.PieceRef(V.FocusedPiece) = 'RF-01', 'e pula titulo');
  Press(VK_UP); Press(VK_UP); Press(VK_UP); Check(V.PieceRef(V.FocusedPiece) = 'purpose', 'cabecalho da tabela nao entra');
  Press(VK_C, [ssCtrl]);
  I := Find('ID | '); K.Talk := ''; V.PressTalk(I); Check(K.Talk = '', 'cabecalho nao tem acao');
  { aviso do capitulo }
  V.SetNote('what', 'Não consegui escrever este capítulo.', 'Tentar de novo'); Pump;
  I := Find('Não consegui'); Check((I > 0) and (V.NoteText('what') <> ''), 'aviso aparece');
  R := V.PieceRect(I); Click(R.Left + 30, R.Bottom - 22); Check(K.Note = 'what', 'botao do aviso: ' + K.Note);
  V.OnNote2 := @K.OnNote2;
  V.SetNote('what', 'Falta um número.', 'Usar a sugestão', 'Responder'); Pump;
  I := Find('Falta um'); R := V.PieceRect(I); K.Note := '';
  Click(R.Left + 30, R.Bottom - 22); Check(K.Note = 'what', 'primeira saida');
  Click(R.Left + 230, R.Bottom - 22); Check(K.Note = '2 what', 'segunda saida: ' + K.Note);
  V.SetNote('what', 'Não consegui escrever este capítulo.', 'Tentar de novo'); Pump;
  Shot('aviso');
  V.SetDoc(Doc('200 mm', 0), 'B', ''); Check(V.NoteText('what') <> '', 'o aviso continua ao trocar o documento');
  V.ClearNotes; Check(Find('Não consegui') < 0, 'e sai');
  { comparacao }
  V.SetDoc(AIDocCompare(Doc('200 mm', 0), Doc('210 mm', 0), N), 'Braço para tampinhas', 'O que mudou'); Pump;
  Check((N = 4) and (V.PieceMark(Find('200 mm')) = admRemoved) and (V.PieceMark(Find('210 mm')) = admAdded) and (V.PieceMark(Find('Levantar')) = admSame), 'o que mudou: ' + IntToStr(N));
  Shot('mudou');
  { comprido: rapido, e a leitura nao pula }
  T := GetTickCount64;
  V.SetDoc(Doc('200 mm', 1500), 'Grande', ''); Pump;
  Check(GetTickCount64 - T < 4000, Format('1500 linhas em %d ms', [GetTickCount64 - T]));
  V.ScrollToChapter('refs'); Y := V.ScrollY; Check((Y > 10000) and (V.CurrentChapter = 2), 'indice leva ao capitulo');
  V.SetDoc(Doc('200 mm', 1500), 'Grande', ''); Check(Abs(V.ScrollY - Y) < 4, 'trocar o documento nao move a leitura');
  Press(VK_HOME); Check(V.ScrollY = 0, 'Home');
  Press(VK_END); Check(V.ScrollY > Y - 800, 'End');
  { estreita: sem indice, sem cortar }
  V.SetDoc(Doc('200 mm', 0), 'Braço', ''); F.Width := 420; Pump;
  Check(V.IndexVisibleWidth = 0, 'estreita: o indice sai');
  R := V.PieceRect(Find('Levantar')); Check(R.Right <= V.ClientWidth, 'cabe na largura');
  Shot('estreita');
  V.ScalePct := 150; Pump; Check(V.PieceRect(Find('Levantar')).Right <= V.ClientWidth, 'cabe em 150%');
  F.Free; K.Free; Pic.Free;
  if Failed = 0 then Writeln(Format('PASS: %d checks (folha, indice, acoes, avisos, comparacao, teclado)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.
