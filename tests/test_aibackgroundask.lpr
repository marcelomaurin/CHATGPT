program test_aibackgroundask;

{ TAIBackgroundAsk com trabalhos de mentira: resposta, andamento, falha,
  excecao, segundo pedido, cancelar, resposta atrasada e fim do programa. }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, aibackgroundask;

type
  TFake = class(TAIBackgroundWork)
    Ms: Integer;
    Mode: (fmOk, fmFail, fmRaise);
    Stubborn: Boolean;             // ignora o pedido de parar
    Text: string;
    function Run(out AAnswer, AReason: string; out ATries: Integer): Boolean; override;
  end;

  TSink = class
    Done, Tries, Shutdown: Integer;
    Ok, Restart, WorkSeen: Boolean;
    Answer, Reason, Progress: string;
    OnMain: Boolean;
    procedure Finished(Sender: TObject; AOk: Boolean; const AAnswer, AReason: string; ATries: Integer);
    procedure Moving(Sender: TObject; const AText: string);
  end;

var
  Passed, Failed, Alive: Integer;
  Ask: TAIBackgroundAsk;
  S: TSink;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function TFake.Run(out AAnswer, AReason: string; out ATries: Integer): Boolean;
var T: QWord;
begin
  InterlockedIncrement(Alive);
  try
    AAnswer := ''; AReason := ''; ATries := 1;
    Report('comecou');
    T := GetTickCount64;
    while (GetTickCount64 - T < Ms) and (Stubborn or not Cancelled) do Sleep(5);
    case Mode of
      fmRaise: raise Exception.Create('estourou');
      fmFail: AReason := 'nao deu';
      fmOk: begin AAnswer := Text; ATries := 2; end;
    end;
    Report('acabou');
    Result := Mode = fmOk;
  finally
    InterlockedDecrement(Alive);
  end;
end;

function Fake(AMs: Integer; const AText: string): TFake;
begin
  Result := TFake.Create; Result.Ms := AMs; Result.Text := AText;
end;

procedure TSink.Finished(Sender: TObject; AOk: Boolean; const AAnswer, AReason: string; ATries: Integer);
var Why: string;
begin
  Inc(Done); Ok := AOk; Answer := AAnswer; Reason := AReason; Tries := ATries;
  OnMain := GetCurrentThreadId = MainThreadID;
  WorkSeen := (Ask.Work is TFake) and not Ask.Busy;
  if Restart then
  begin
    Restart := False;
    Check(Ask.Start(Fake(20, 'segunda'), Why), 'outro pedido dentro do aviso');
  end;
end;

procedure TSink.Moving(Sender: TObject; const AText: string);
begin
  Progress := Progress + AText + ';';
  OnMain := OnMain and (GetCurrentThreadId = MainThreadID);
end;

procedure Clear;
begin
  S.Done := 0; S.Ok := False; S.Answer := ''; S.Reason := ''; S.Progress := ''; S.OnMain := True;
end;

procedure Wait(Ms: Integer; UntilDone: Integer = MaxInt);
var T: QWord;
begin
  T := GetTickCount64;
  while (GetTickCount64 - T < Ms) and (S.Done < UntilDone) do CheckSynchronize(5);
end;

var Why: string; T: QWord; W: TFake; I: Integer;
begin
  S := TSink.Create;
  Ask := TAIBackgroundAsk.Create(nil);
  Ask.OnDone := @S.Finished; Ask.OnProgress := @S.Moving;

  Clear;
  T := GetTickCount64;
  Check(Ask.Start(Fake(120, 'resposta'), Why) and (GetTickCount64 - T < 60), 'Start volta na hora');
  Check(Ask.Busy and (Ask.Count = 1), 'ocupado');
  Check(not Ask.Start(Fake(1, 'x'), Why) and (Why <> ''), 'segundo pedido recusado: ' + Why);
  Wait(60);
  Check((S.Done = 0) and (Ask.ElapsedMs >= 50), 'ainda esperando, com o tempo');
  Wait(3000, 1);
  Check((S.Done = 1) and S.Ok and (S.Answer = 'resposta') and (S.Tries = 2), 'resposta entregue uma vez');
  Check(S.Progress = 'comecou;acabou;', 'andamento em ordem: ' + S.Progress);
  Check(S.OnMain, 'avisos na linha principal');
  Check(S.WorkSeen and (Ask.Work = nil), 'o trabalho fica visivel so durante o aviso');
  Check(not Ask.Busy and (Ask.ElapsedMs = 0), 'livre no fim');

  Clear; W := Fake(5, ''); W.Mode := fmFail; Ask.Start(W, Why); Wait(3000, 1);
  Check((S.Done = 1) and not S.Ok and (S.Reason = 'nao deu'), 'falha com o motivo');
  Clear; W := Fake(5, ''); W.Mode := fmRaise; Ask.Start(W, Why); Wait(3000, 1);
  Check((S.Done = 1) and not S.Ok and (S.Reason = 'estourou'), 'excecao chega como falha');

  Clear; S.Restart := True; Ask.Start(Fake(5, 'primeira'), Why); Wait(3000, 2);
  Check((S.Done = 2) and (S.Answer = 'segunda'), 'pedido encadeado');

  { trabalho teimoso: cancelar volta na hora e a resposta atrasada se perde }
  Clear; W := Fake(300, 'atrasada'); W.Stubborn := True; Ask.Start(W, Why); Wait(30);
  T := GetTickCount64; Ask.Cancel;
  Check((GetTickCount64 - T < 100) and not Ask.Busy, 'cancelar volta na hora');
  Clear;
  Check(Ask.Start(Fake(50, 'nova'), Why), 'novo pedido logo depois de cancelar');
  Wait(600);
  Check((S.Done = 1) and (S.Answer = 'nova') and (Pos('acabou;acabou', S.Progress) = 0), 'so chega a resposta do pedido novo: ' + S.Answer);
  Ask.Cancel;
  Check(True, 'cancelar parado nao faz nada');

  for I := 1 to 40 do begin Ask.Start(Fake(I mod 4, 'x'), Why); if Odd(I) then Ask.Cancel else Wait(500, S.Done + 1); end;
  Wait(100);
  Check(not Ask.Busy and (Alive = 0), 'quarenta pedidos seguidos, nenhuma linha viva');

  { destruir no meio }
  Clear; Ask.Start(Fake(5000, 'x'), Why); Wait(20);
  T := GetTickCount64; Ask.Free;
  Check(GetTickCount64 - T < 1000, 'destruir para o trabalho que obedece');
  Ask := TAIBackgroundAsk.Create(nil); Ask.OnDone := @S.Finished; Ask.ShutdownWaitMs := 200;
  W := Fake(700, 'x'); W.Stubborn := True; Ask.Start(W, Why); Wait(20);
  T := GetTickCount64; Ask.Free;
  Check((GetTickCount64 - T >= 180) and (GetTickCount64 - T < 600), 'destruir espera so o limite');
  Wait(900);
  Check((S.Done = 0) and (Alive = 0), 'nada chega depois de destruir');
  S.Free;
  if Failed = 0 then Writeln(Format('PASS: %d checks', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d', [Failed, Passed + Failed])); Halt(1); end;
end.
