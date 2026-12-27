program test_aitextpack;
{ Teste de console (sem LCL) do texto compactado.
  Compilar: fpc -Fu"../pacote/AI Project Core" test_aitextpack.lpr }
{$mode objfpc}{$H+}
uses Classes, SysUtils, aitextpack;
var Passed, Failed, I: Integer; S, P, T, Err: string;
procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then Inc(Passed) else begin Inc(Failed); Writeln('FALHOU: ', What); end;
end;
begin
  S := '';
  for I := 1 to 5000 do S := S + '{"id":"T-' + IntToStr(I) + '","name":"Peça ç ã é"}' + LineEnding;
  P := AIPackText(S);
  Check(Length(P) < Length(S) div 4, Format('compacta: %d para %d', [Length(S), Length(P)]));
  Check(AITryUnpackText(P, T, Err) and (T = S), 'ida e volta: ' + Err);
  Check(AITryUnpackText(AIPackText(''), T, Err) and (T = ''), 'vazio');
  Check(AITryUnpackText(AIPackText(#0#255'x'), T, Err) and (T = #0#255'x'), 'bytes quaisquer');
  Check(not AITryUnpackText(Copy(P, 1, Length(P) div 2), T, Err) and (T = ''), 'cortado e recusado: ' + Err);
  Check(not AITryUnpackText('zb1:' + StringOfChar('0', 40) + Copy(P, 45, MaxInt), T, Err) and (T = ''), 'impressao errada e recusada');
  Check(not AITryUnpackText('{"x":1}', T, Err) and not AITryUnpackText('', T, Err), 'outro formato');
  if Failed = 0 then Writeln(Format('PASS: %d checks (texto compactado)', [Passed]))
  else begin Writeln(Format('FAIL: %d de %d checks', [Failed, Passed + Failed])); Halt(1); end;
end.
