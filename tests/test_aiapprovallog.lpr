program test_aiapprovallog;

{ Teste de console (sem LCL) da aprovacao por versao.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aiapprovallog.lpr }

{$mode objfpc}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cwstring,{$ENDIF} Classes, SysUtils, fpjson, jsonparser, aijsonutils, aiapprovallog;

var
  Passed, Failed: Integer;
  L: TAIApprovalLog;
  Err: string;
  T0: TDateTime;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;

function Rules(const APeople: string; AQuorum: Integer = 0): TAIApprovalRules;
begin
  Result := L.Rules; Result.Need := aanNeeded; Result.Approvers := AIReadApprovers(APeople); Result.Quorum := AQuorum;
end;

function Say(AWho: Integer; AVersion: Integer; ADecision: TAIApprovalDecision; const AReason: string = ''): Boolean;
var A: TAIApprovalAnswer;
begin
  A := Default(TAIApprovalAnswer); A.Approver := L.Rules.Approvers[AWho].Id; A.Version := AVersion; A.Decision := ADecision;
  A.Reason := AReason; A.Form := aafReported; A.By := 'Marcelo';
  Result := L.Respond(A, 'Marcelo', T0 + 1, Err);
end;

procedure TestRead;
var P: TAIApprovers;
begin
  P := AIReadApprovers('Carla Souza, carla@x.com; Bruno Lima (61) 99999-0000');
  Check((Length(P) = 2) and (P[0].Name = 'Carla Souza') and (P[0].Contact = 'carla@x.com') and (P[1].Name = 'Bruno Lima') and (P[1].Contact = '(61) 99999-0000'), 'nomes e contatos');
  P := AIReadApprovers(AIPeopleText(P)); Check((Length(P) = 2) and (P[0].Contact = 'carla@x.com') and (P[1].Contact = '(61) 99999-0000'), 'ida e volta do texto');
  P := AIReadApprovers('Carla e Bruno <bruno@x.com>');
  Check((Length(P) = 2) and (P[1].Name = 'Bruno') and (P[1].Contact = 'bruno@x.com'), 'e entre dois nomes');
  P := AIReadApprovers('Andre e Helena'); Check((Length(P) = 2) and (P[0].Name = 'Andre'), 'o e de dentro do nome fica');
  Check((AIReadApprovers(' , ;') = nil) and (AIReadApprovers('x@y.com') = nil), 'so contato nao e pessoa');
end;

procedure TestRules;
var R: TAIApprovalRules;
begin
  Check(L.Empty and (L.Status(1, 'a').State = aasUnset), 'sem escolha, nada e presumido');
  R := L.Rules; Check(not L.SetRules(R, 'Marcelo', T0, Err), 'sem escolha nao grava');
  R.Need := aanWaived; Check(not L.SetRules(R, '', T0, Err), 'sem autor nao grava');
  Check(L.SetRules(R, 'Marcelo', T0, Err) and (L.Status(1, 'a').State = aasWaived) and (L.EventCount = 1) and (L.Events[0].By = 'Marcelo'), 'dispensada, com autor');
  R := L.Rules; R.Need := aanNeeded; Check(L.SetRules(R, 'Marcelo', T0, Err) and (L.Status(1, 'a').State = aasNoApprover), 'sem lista, ninguem aprova');
  Check(L.AddRequest(1, 'a', 'Marcelo', T0, Err) = '', 'sem aprovador nao ha pedido');
  Check(not L.SetRules(Rules('Carla; carla'), 'Marcelo', T0, Err), 'repetido');
  Check(L.SetRules(Rules('Carla; Bruno'), 'Marcelo', T0, Err) and (L.Rules.Approvers[1].Id = 'AP-2') and (L.Status(1, 'a').State = aasNoRequest), 'dois aprovadores: ' + Err);
end;

procedure TestAnswers;
var A: TAIApprovalAnswer; R: TAIApprovalRules; N: Integer;
begin
  Check(not Say(0, 1, aadApproved), 'sem pedido nao ha resposta');
  Check(L.AddRequest(1, 'a', 'Marcelo', T0, Err) = 'PA-01', 'pedido');
  Check((L.Status(1, 'a').State = aasWaiting) and (AIApproverNames(L.Status(1, 'a').Missing) = 'Carla, Bruno'), 'aguardando os dois');
  Check(Say(0, 1, aadApproved) and (L.Status(1, 'a').State = aasWaiting) and (AIApproverNames(L.Status(1, 'a').Missing) = 'Bruno'), 'todos: um so nao libera');
  Check(not Say(1, 1, aadRejected) and (Err <> ''), 'recusar pede o motivo');
  Check(Say(1, 1, aadChanges, 'Falta o peso') and (L.Status(1, 'a').State = aasRejected) and (L.Answers[L.Status(1, 'a').Blocking].Reason = 'Falta o peso'), 'pediu mudanca');
  Check(Say(1, 1, aadApproved) and (L.Status(1, 'a').State = aasApproved) and (L.AnswerCount = 3), 'vale a ultima, e todas ficam');
  Check(L.Status(1, 'b').State = aasNoRequest, 'outro conteudo com o mesmo numero nao vale');
  Check((L.Status(2, 'c').State = aasExpired) and (L.Status(2, 'c').Previous = 1), 'versao nova vence a aprovacao');
  { a regra pode manter }
  Check(not L.Carry(1, 'a', 2, 'c', T0), 'sempre volta: nao mantem');
  R := L.Rules; R.Change := aacNever; L.SetRules(R, 'Marcelo', T0, Err);
  Check(L.Carry(1, 'a', 2, 'c', T0) and (L.Status(2, 'c').State = aasApproved) and L.Status(2, 'c').Carried and (L.Status(3, 'd').State = aasExpired), 'mantida pela regra, so para aquela');
  { resposta da versao antiga nao vale para a nova }
  L.AddRequest(3, 'd', 'Marcelo', T0, Err);
  Check(Say(0, 1, aadRejected, 'mudei de ideia') and (L.Status(3, 'd').State = aasWaiting), 'resposta da 1 nao mexe na 3');
  { desenvolvedor, desconhecido, forma e data }
  R := L.Rules; SetLength(R.Approvers, 3); R.Approvers[2] := AIApprover('marcelo', ''); N := L.RequestCount;
  Check(L.SetRules(R, 'Marcelo', T0, Err) and (L.OpenRequest = -1) and (L.Requests[N - 1].CancelReason = 'approvers') and (L.Rules.Approvers[0].Id = 'AP-1'), 'trocar aprovador cancela o pedido');
  L.AddRequest(3, 'd', 'Marcelo', T0, Err);
  Check(not Say(2, 3, aadApproved) and (Pos('desenvolve', Err) > 0), 'quem desenvolve nao aprova');
  R := L.Rules; R.DeveloperMay := True; L.SetRules(R, 'Marcelo', T0, Err); Check(Say(2, 3, aadApproved) and (L.OpenRequest >= 0), 'a nao ser que a regra deixe');
  A := Default(TAIApprovalAnswer); A.Approver := 'AP-9'; A.Version := 3; A.By := 'x'; Check(not L.Respond(A, '', T0, Err), 'fora da lista');
  A.Approver := 'AP-1'; A.At := T0 + 9; Check(not L.Respond(A, '', T0, Err), 'data que nao chegou');
  A.At := 0; A.By := ''; Check(not L.Respond(A, '', T0, Err), 'informada sem quem informou');
  R := L.Rules; R.Forms := aapDirect; L.SetRules(R, 'Marcelo', T0, Err); A.By := 'x'; Check(not L.Respond(A, '', T0, Err) and (Pos('forma', Err) > 0), 'forma nao aceita');
  A.Form := aafDirect; Check(L.Respond(A, '', T0, Err) and (L.Answers[L.AnswerCount - 1].By = ''), 'direta nao tem quem informou');
  { um so; prazo; cancelar }
  L.Clear; Check(L.SetRules(Rules('Carla; Bruno; Ana', 1), 'Marcelo', T0, Err), 'regra um so'); L.AddRequest(1, 'a', 'Marcelo', T0, Err);
  Check(Say(1, 1, aadRejected, 'caro') and (L.Status(1, 'a').State = aasRejected) and Say(2, 1, aadApproved) and (L.Status(1, 'a').State = aasApproved), 'um so libera');
  Check((L.LateDays(T0 + 30) = 0), 'sem prazo'); R := L.Rules; R.Days := 5; L.SetRules(R, 'Marcelo', T0, Err);
  Check((L.LateDays(T0 + 4) = 0) and (L.LateDays(T0 + 8) = 3) and L.Remind(T0 + 8), 'o prazo so avisa');
  Check(L.CancelRequest('Marcelo', 'mudei', T0) and not L.CancelRequest('Marcelo', '', T0) and not L.Remind(T0), 'cancelar');
  R := L.Rules; R.Quorum := 3; Check(L.SetRules(R, 'Marcelo', T0, Err) and (L.Rules.Quorum = 0), 'tres de tres e todos');
end;

procedure TestJSON;
var O: TJSONObject; S: string; M: TAIApprovalLog;

  procedure Bad(const AFrom, ATo, What: string);
  var D: TJSONData; Raised: Boolean;
  begin
    Check(Pos(AFrom, S) > 0, What + ': o trecho existe');
    D := GetJSON(StringReplace(S, AFrom, ATo, []), True); Raised := False;
    try try M.LoadJSON(D as TJSONObject); except on EAIJSONFormat do Raised := True; end; finally D.Free; end;
    O := M.ToJSON; Check(Raised and (O.AsJSON = S), What + ' recusa e nao muda nada'); O.Free;
  end;

begin
  L.AddRequest(2, 'z', 'Marcelo', T0, Err); Say(0, 2, aadApproved);
  O := L.ToJSON; S := O.AsJSON; M := TAIApprovalLog.Create;
  try
    M.LoadJSON(O); O.Free; O := M.ToJSON;
    Check((O.AsJSON = S) and (M.Status(2, 'z').State = L.Status(2, 'z').State) and (M.EventCount = L.EventCount), 'ida e volta'); O.Free;
    Bad('"need" : "yes"', '"need" : "talvez"', 'necessidade desconhecida');
    Bad('"decision" : "approved"', '"decision" : "ok"', 'decisao desconhecida');
    Bad('"reported_by" : "Marcelo"', '"reported_by" : ""', 'informada sem autor');
    Bad('"cancelled_at"', '"x"', 'pedido aberto no meio');
    M.LoadJSON(nil); Check(M.Empty, 'nil limpa');
  finally M.Free; end;
end;

begin
  Passed := 0; Failed := 0; T0 := EncodeDate(2026, 12, 27) + 0.5;
  L := TAIApprovalLog.Create;
  TestRead; TestRules; TestAnswers; TestJSON;
  L.Free;
  if Failed = 0 then Writeln('PASS: ', Passed, ' checks') else begin Writeln('FAIL: ', Failed, ' de ', Passed + Failed); Halt(1); end;
end.
