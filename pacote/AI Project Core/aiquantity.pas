unit aiquantity;

{ AI Project Core - medidas escritas em texto livre, em portugues.

  "Gabinete com no maximo 30 cm" vira: comprimento, ate 300 mm, sobre
  "gabinete". Serve para comparar o que a pessoa disse em lugares diferentes,
  sem IA e sempre com a mesma resposta.

  Na duvida, fica de fora: unidade que nao conhece, codigo como M3 ou RQ-04,
  data e frase com "nao" sem limite claro nao viram medida. Quem chama decide o
  que fazer com cada uma; aqui nada e corrigido nem suposto.

  So FCL, sem tela e sem rede. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  TAIQuantityKind = (aqkLength, aqkMass, aqkTime, aqkMoney, aqkPower, aqkVoltage, aqkCurrent, aqkTemperature,
    aqkSpeed, aqkVolume, aqkRotation, aqkPercent);

  TAIWords = array of string;
  TAIDoubles = array of Double;

  TAIQuantity = record
    Kind: TAIQuantityKind;
    { na unidade base: mm, g, min, R$, W, V, A, grau C, mm/s, L, rpm, % }
    HasLow, HasHigh: Boolean;      // "ate 5" so tem o de cima; "5" tem os dois iguais
    Low, High: Double;
    Exact: Boolean;                // sem limite, faixa ou "cerca de"
    Sizes: TAIDoubles;             // 220 x 220 x 250; vazio quando e um valor so
    Raw: string;                   // como esta escrito, com a unidade
    Start: Integer;                // onde comeca no texto
    Words: TAIWords;               // do que se fala: sem acento, sem plural, em ordem
  end;
  TAIQuantities = array of TAIQuantity;

{ minusculas, sem acento }
function AIFold(const S: string): string;
function AIFindQuantities(const S: string): TAIQuantities;
{ valor em texto: "380 mm", "1,5 kg", "2 h" }
function AIQuantityText(AKind: TAIQuantityKind; AValue: Double): string;
{ os dois podem ser verdade ao mesmo tempo? Folga de 0,5 % para arredondamento }
function AIQuantitiesMeet(const A, B: TAIQuantity): Boolean;
function AIHasWord(const W: TAIWords; const Names: array of string): Boolean;
function AISameWords(const A, B: TAIWords): Boolean;
{ tudo de A esta em B }
function AIWordsInside(const A, B: TAIWords): Boolean;

implementation

type
  TTokenKind = (tkWord, tkNumber, tkOther);
  TToken = record Kind: TTokenKind; Text, Plain: string; Start: Integer; Glued: Boolean; end;
  TUnit = record Name: string; Kind: TAIQuantityKind; Factor: Double; end;

const
  UNITS: array[0..55] of TUnit = (
    (Name: 'mm'; Kind: aqkLength; Factor: 1), (Name: 'milimetro'; Kind: aqkLength; Factor: 1), (Name: 'milimetros'; Kind: aqkLength; Factor: 1),
    (Name: 'cm'; Kind: aqkLength; Factor: 10), (Name: 'centimetro'; Kind: aqkLength; Factor: 10), (Name: 'centimetros'; Kind: aqkLength; Factor: 10),
    (Name: 'm'; Kind: aqkLength; Factor: 1000), (Name: 'metro'; Kind: aqkLength; Factor: 1000), (Name: 'metros'; Kind: aqkLength; Factor: 1000),
    (Name: 'km'; Kind: aqkLength; Factor: 1E6), (Name: 'pol'; Kind: aqkLength; Factor: 25.4), (Name: 'polegada'; Kind: aqkLength; Factor: 25.4),
    (Name: 'polegadas'; Kind: aqkLength; Factor: 25.4),
    (Name: 'g'; Kind: aqkMass; Factor: 1), (Name: 'grama'; Kind: aqkMass; Factor: 1), (Name: 'gramas'; Kind: aqkMass; Factor: 1),
    (Name: 'kg'; Kind: aqkMass; Factor: 1000), (Name: 'quilo'; Kind: aqkMass; Factor: 1000), (Name: 'quilos'; Kind: aqkMass; Factor: 1000),
    (Name: 't'; Kind: aqkMass; Factor: 1E6), (Name: 'tonelada'; Kind: aqkMass; Factor: 1E6), (Name: 'toneladas'; Kind: aqkMass; Factor: 1E6),
    (Name: 's'; Kind: aqkTime; Factor: 1 / 60), (Name: 'segundo'; Kind: aqkTime; Factor: 1 / 60), (Name: 'segundos'; Kind: aqkTime; Factor: 1 / 60),
    (Name: 'min'; Kind: aqkTime; Factor: 1), (Name: 'minuto'; Kind: aqkTime; Factor: 1), (Name: 'minutos'; Kind: aqkTime; Factor: 1),
    (Name: 'h'; Kind: aqkTime; Factor: 60), (Name: 'hora'; Kind: aqkTime; Factor: 60), (Name: 'horas'; Kind: aqkTime; Factor: 60),
    (Name: 'dia'; Kind: aqkTime; Factor: 1440), (Name: 'dias'; Kind: aqkTime; Factor: 1440),
    (Name: 'semana'; Kind: aqkTime; Factor: 10080), (Name: 'semanas'; Kind: aqkTime; Factor: 10080),
    (Name: 'reais'; Kind: aqkMoney; Factor: 1), (Name: 'real'; Kind: aqkMoney; Factor: 1),
    (Name: 'w'; Kind: aqkPower; Factor: 1), (Name: 'watts'; Kind: aqkPower; Factor: 1), (Name: 'kw'; Kind: aqkPower; Factor: 1000),
    (Name: 'v'; Kind: aqkVoltage; Factor: 1), (Name: 'volts'; Kind: aqkVoltage; Factor: 1),
    (Name: 'ma'; Kind: aqkCurrent; Factor: 0.001), (Name: 'amperes'; Kind: aqkCurrent; Factor: 1),
    (Name: '°c'; Kind: aqkTemperature; Factor: 1), (Name: 'ºc'; Kind: aqkTemperature; Factor: 1),
    (Name: 'mm/s'; Kind: aqkSpeed; Factor: 1), (Name: 'mm/min'; Kind: aqkSpeed; Factor: 1 / 60), (Name: 'm/s'; Kind: aqkSpeed; Factor: 1000),
    (Name: 'm/min'; Kind: aqkSpeed; Factor: 1000 / 60), (Name: 'km/h'; Kind: aqkSpeed; Factor: 1E6 / 3600),
    (Name: 'l'; Kind: aqkVolume; Factor: 1), (Name: 'litros'; Kind: aqkVolume; Factor: 1), (Name: 'ml'; Kind: aqkVolume; Factor: 0.001),
    (Name: 'rpm'; Kind: aqkRotation; Factor: 1), (Name: 'cv'; Kind: aqkPower; Factor: 735.5));
  { palavras que dizem limite; vale a que termina mais perto do numero }
  AT_MOST: array[0..19] of string = ('no maximo', 'maximo', 'maxima', 'maximo de', 'maxima de', 'ate', 'menos de', 'menor que', 'menor do que',
    'nao passar de', 'nao pode passar de', 'nao passa de', 'nao ultrapassar', 'limite de', 'abaixo de', 'inferior a', 'nao mais de', 'nao mais que',
    'nao pode ser maior que', 'nao pode ter mais de');
  AT_LEAST: array[0..16] of string = ('no minimo', 'minimo', 'minima', 'minimo de', 'minima de', 'pelo menos', 'ao menos', 'mais de', 'maior que',
    'maior do que', 'a partir de', 'acima de', 'superior a', 'nao menos de', 'nao menos que', 'nao pode ser menor que', 'nao pode ter menos de');
  ABOUT: array[0..6] of string = ('cerca de', 'aproximadamente', 'uns', 'umas', 'por volta de', 'mais ou menos', 'perto de');
  { nao dizem do que se fala }
  EMPTY_WORDS: array[0..88] of string = ('a', 'o', 'as', 'os', 'de', 'do', 'da', 'dos', 'das', 'em', 'no', 'na', 'nos', 'nas', 'e', 'ou', 'um', 'uma',
    'com', 'sem', 'para', 'pra', 'por', 'que', 'se', 'ser', 'ter', 'tem', 'deve', 'devem', 'pode', 'podem', 'precisa', 'mede', 'medir', 'medida', 'medindo',
    'ate', 'maximo', 'maxima', 'minimo', 'minima', 'menos', 'mais', 'menor', 'maior', 'limite', 'cerca', 'aproximadamente', 'uns', 'umas', 'volta', 'perto',
    'abaixo', 'acima', 'inferior', 'superior', 'partir', 'pelo', 'pela', 'ao', 'nao', 'passar', 'passa', 'ultrapassar', 'x', 'r', 'e', 'sera', 'fica',
    'ficar', 'tera', 'seu', 'sua', 'este', 'esta', 'esse', 'essa', 'entre', 'total', 'projeto', 'tamanho', 'valor', 'vai', 'usar', 'usa', 'ha', 'so', 'apenas');
  { a mesma ideia escrita de outro jeito }
  SAME: array[0..13, 0..1] of string = (('pesa', 'peso'), ('pesar', 'peso'), ('pesando', 'peso'), ('massa', 'peso'), ('custa', 'custo'), ('custar', 'custo'),
    ('gasto', 'custo'), ('orcamento', 'custo'), ('largo', 'largura'), ('alto', 'altura'), ('fundo', 'profundidade'), ('comprido', 'comprimento'),
    ('internos', 'interno'), ('internas', 'interna'));
  ACCENTS = 'á=a|à=a|â=a|ã=a|ä=a|é=e|ê=e|è=e|í=i|ó=o|ô=o|õ=o|ö=o|ú=u|ü=u|ç=c|ñ=n|Á=a|À=a|Â=a|Ã=a|É=e|Ê=e|Í=i|Ó=o|Ô=o|Õ=o|Ú=u|Ü=u|Ç=c|';
  BASE_NAMES: array[TAIQuantityKind] of string = ('mm', 'g', 'min', 'R$', 'W', 'V', 'A', '°C', 'mm/s', 'L', 'rpm', '%');

function AIFold(const S: string): string;
var P, E, Q: Integer; T: string;
begin
  Result := S; T := ACCENTS;
  P := 1;
  while P < Length(T) do
  begin
    E := P + Pos('=', Copy(T, P, MaxInt)) - 1;
    Q := E + Pos('|', Copy(T, E, MaxInt)) - 1;
    if Pos(Copy(T, P, E - P), Result) > 0 then
      Result := StringReplace(Result, Copy(T, P, E - P), Copy(T, E + 1, Q - E - 1), [rfReplaceAll]);
    P := Q + 1;
  end;
  Result := LowerCase(Result);
end;

function Listed(const S: string; const Names: array of string): Boolean;
var N: string;
begin
  for N in Names do if N = S then Exit(True);
  Result := False;
end;

function AIHasWord(const W: TAIWords; const Names: array of string): Boolean;
var S: string;
begin
  for S in W do if Listed(S, Names) then Exit(True);
  Result := False;
end;

function AIWordsInside(const A, B: TAIWords): Boolean;
var S: string;
begin
  for S in A do if not Listed(S, B) then Exit(False);
  Result := True;
end;

function AISameWords(const A, B: TAIWords): Boolean;
begin
  Result := AIWordsInside(A, B) and AIWordsInside(B, A);
end;

procedure AddWord(var W: TAIWords; const APlain: string);
var S: string; I, K: Integer;
begin
  S := APlain;
  if (S = '') or Listed(S, EMPTY_WORDS) then Exit;
  for I := 0 to High(SAME) do if SAME[I, 0] = S then S := SAME[I, 1];
  if (Length(S) > 3) and (S[Length(S)] = 's') then
    if Copy(S, Length(S) - 2, 3) = 'oes' then S := Copy(S, 1, Length(S) - 3) + 'ao' else SetLength(S, Length(S) - 1);
  if Listed(S, W) or Listed(S, EMPTY_WORDS) then Exit;
  K := Length(W); SetLength(W, K + 1);
  while (K > 0) and (W[K - 1] > S) do begin W[K] := W[K - 1]; Dec(K); end;
  W[K] := S;
end;

type
  TTokens = array of TToken;

function Tokens(const S: string): TTokens;
var I, J: Integer; T: TToken;

  function Letter(C: Char): Boolean;
  begin Result := (C in ['a'..'z', 'A'..'Z', '_']) or (C >= #128); end;

begin
  Result := nil; I := 1;
  while I <= Length(S) do
  begin
    if S[I] <= ' ' then begin Inc(I); Continue; end;
    J := I + 1;
    if S[I] in ['0'..'9'] then
    begin
      T.Kind := tkNumber;
      while (J <= Length(S)) and ((S[J] in ['0'..'9']) or ((S[J] in ['.', ',']) and (J < Length(S)) and (S[J + 1] in ['0'..'9']))) do Inc(J);
    end
    else if Letter(S[I]) then
    begin
      T.Kind := tkWord;
      while (J <= Length(S)) and Letter(S[J]) do Inc(J);
      { o sinal de vezes e uma letra so }
      if Copy(S, I, 2) = '×' then J := I + 2;
    end
    else T.Kind := tkOther;
    T.Text := Copy(S, I, J - I); T.Start := I; T.Plain := AIFold(T.Text);
    if T.Text = '×' then T.Plain := 'x';
    T.Glued := (I > 1) and (S[I - 1] > ' ');
    SetLength(Result, Length(Result) + 1); Result[High(Result)] := T;
    I := J;
  end;
end;

{ 1.500,5 e 1.500 no jeito brasileiro; 1.5 com ponto decimal tambem }
function Number(const S: string): Double;
var T: string; I, Run: Integer; Thousands: Boolean; F: TFormatSettings;
begin
  T := S; F := DefaultFormatSettings; F.DecimalSeparator := '.'; F.ThousandSeparator := #0;
  if Pos(',', T) > 0 then
    T := StringReplace(StringReplace(T, '.', '', [rfReplaceAll]), ',', '.', [])
  else if Pos('.', T) > 0 then
  begin
    Thousands := (Pos('.', T) <= 4) and (T[1] <> '0'); Run := 0;
    for I := Pos('.', T) + 1 to Length(T) + 1 do
      if (I > Length(T)) or (T[I] = '.') then begin Thousands := Thousands and (Run = 3); Run := 0; end else Inc(Run);
    if Thousands then T := StringReplace(T, '.', '', [rfReplaceAll]);
  end;
  if not TryStrToFloat(T, Result, F) then Result := -1;
end;

function AIFindQuantities(const S: string): TAIQuantities;
var T: TTokens; I, K, From, Stop, Finish: Integer; Q: TAIQuantity; V, V2, Factor: Double; Before, After: string; Range, Two: Boolean;

  function Plain(N: Integer): string;
  begin if (N >= 0) and (N <= High(T)) then Result := T[N].Plain else Result := ''; end;

  function IsNumber(N: Integer): Boolean;
  begin Result := (N >= 0) and (N <= High(T)) and (T[N].Kind = tkNumber); end;

  { unidade a partir de N; Stop fica no primeiro depois dela }
  function UnitAt(N: Integer; out AKind: TAIQuantityKind; out AFactor: Double): Boolean;
  var U: TUnit; W: string;
  begin
    Result := False; Stop := N;
    if N > High(T) then Exit;
    if T[N].Text = '%' then begin AKind := aqkPercent; AFactor := 1; Stop := N + 1; Exit(True); end;
    if T[N].Text = '"' then begin AKind := aqkLength; AFactor := 25.4; Stop := N + 1; Exit(True); end;
    if T[N].Kind <> tkWord then Exit;
    W := T[N].Plain; Stop := N + 1;
    if (Plain(N + 1) = '/') and T[N + 1].Glued then
    begin
      { mm/s e outra coisa, e kg/m nao se conhece: nunca le so a primeira parte }
      if Plain(N + 2) = '' then Exit(False);
      W := W + '/' + Plain(N + 2); Stop := N + 3;
    end;
    { "2 A" e corrente, "2 a" e artigo; "5 M" nao e metro }
    if T[N].Text = 'A' then begin AKind := aqkCurrent; AFactor := 1; Exit(True); end;
    if T[N].Text = 'M' then Exit(False);
    for U in UNITS do if U.Name = W then begin AKind := U.Kind; AFactor := U.Factor; Exit(True); end;
  end;

  function Between(A, B: Integer): string;
  var N: Integer;
  begin
    Result := ' ';
    for N := A to B do if (N >= 0) and (N <= High(T)) then
      if T[N].Kind = tkOther then Result := Result + '| ' else Result := Result + T[N].Plain + ' ';
  end;

  { onde termina a ultima da lista; empate fica com a mais comprida }
  procedure Last(const Names: array of string; out AEnd, ALen: Integer);
  var N: string; P, From: Integer;
  begin
    AEnd := 0; ALen := 0;
    for N in Names do
    begin
      From := 1;
      repeat
        P := Pos(' ' + N + ' ', Copy(Before, From, MaxInt));
        if P = 0 then Break;
        P := From + P - 1;
        if (P + Length(N) > AEnd) or ((P + Length(N) = AEnd) and (Length(N) > ALen)) then begin AEnd := P + Length(N); ALen := Length(N); end;
        From := P + 1;
      until False;
    end;
  end;

  procedure Limits;
  var EMax, LMax, EMin, LMin, EAbout, LAbout: Integer; Upper, Lower, Near: Boolean;
  begin
    Last(AT_MOST, EMax, LMax); Last(AT_LEAST, EMin, LMin); Last(ABOUT, EAbout, LAbout);
    Upper := (EMax > 0) and ((EMax > EMin) or ((EMax = EMin) and (LMax > LMin)));
    Lower := (EMin > 0) and not Upper;
    Near := (EAbout > EMax) and (EAbout > EMin);
    if (Pos(' no maximo ', After) = 1) or (Pos(' ou menos ', After) = 1) then begin Upper := True; Lower := False; Near := False; end;
    if (Pos(' no minimo ', After) = 1) or (Pos(' ou mais ', After) = 1) then begin Lower := True; Upper := False; Near := False; end;
    if Near then begin Q.Low := Q.Low * 0.9; Q.High := Q.High * 1.1; end
    else if Upper then Q.HasLow := False
    else if Lower then Q.HasHigh := False;
    Q.Exact := not (Near or Upper or Lower or Range);
  end;

begin
  Result := nil; T := Tokens(S); From := 0; I := 0;
  while I <= High(T) do
  begin
    { M3, RQ-04, 12/05: nao sao medidas }
    if (T[I].Kind <> tkNumber) or (T[I].Glued and (I > 0) and
      (((T[I - 1].Kind = tkWord) and (T[I - 1].Plain <> 'x')) or (T[I - 1].Text = '/') or (T[I - 1].Text = ':') or
      ((T[I - 1].Text = '-') and T[I - 1].Glued and not IsNumber(I - 2)))) or ((Plain(I + 1) = '/') and IsNumber(I + 2)) then
    begin Inc(I); Continue; end;
    Q := Default(TAIQuantity); Range := False; Two := False;
    V := Number(T[I].Text); K := I; Q.Start := T[I].Start; Factor := 1;
    if (Plain(I - 1) = '$') and (Plain(I - 2) = 'r') then
    begin
      Q.Kind := aqkMoney; Q.Start := T[I - 2].Start; Stop := I + 1; V2 := V;
      if Plain(Stop) = 'mil' then begin V := V * 1000; V2 := V; Inc(Stop); end;
    end
    else
    begin
      V2 := V;
      if (Plain(I + 1) = 'x') and IsNumber(I + 2) then
      begin
        { 220 x 220 x 250 mm }
        SetLength(Q.Sizes, 1); Q.Sizes[0] := V;
        while (Plain(K + 1) = 'x') and IsNumber(K + 2) do
        begin Inc(K, 2); SetLength(Q.Sizes, Length(Q.Sizes) + 1); Q.Sizes[High(Q.Sizes)] := Number(T[K].Text); end;
      end
      else if IsNumber(I + 2) and ((Plain(I + 1) = 'a') or (Plain(I + 1) = '-') or ((Plain(I + 1) = 'e') and (Plain(I - 1) = 'entre'))) then
      begin Range := True; K := I + 2; V2 := Number(T[K].Text); end;
      if not UnitAt(K + 1, Q.Kind, Factor) then begin I := K + 1; Continue; end;
      { 10 mm a 20 mm }
      if not Range and (Q.Sizes = nil) and (Plain(Stop) = 'a') and IsNumber(Stop + 1) then
      begin
        Finish := Stop;
        if UnitAt(Finish + 2, Q.Kind, Factor) then begin Range := True; Two := True; V2 := Number(T[Finish + 1].Text); end
        else begin Stop := Finish; UnitAt(K + 1, Q.Kind, Factor); end;
      end;
    end;
    if (V < 0) or (V2 < 0) then begin I := Stop; Continue; end;
    if Two then begin Finish := Stop; UnitAt(K + 1, Q.Kind, Q.Low); Q.Low := V * Q.Low; Stop := Finish; end else Q.Low := V * Factor;
    Q.High := V2 * Factor; Q.HasLow := True; Q.HasHigh := True;
    if Q.Low > Q.High then begin V := Q.Low; Q.Low := Q.High; Q.High := V; end;
    for K := 0 to High(Q.Sizes) do Q.Sizes[K] := Q.Sizes[K] * Factor;
    Finish := T[Stop - 1].Start + Length(T[Stop - 1].Text);
    Q.Raw := Copy(S, Q.Start, Finish - Q.Start);
    Before := Between(From, I - 1); After := Between(Stop, Stop + 1);
    Limits;
    for K := From to I - 1 do if T[K].Kind = tkWord then AddWord(Q.Words, T[K].Plain);
    From := Stop; I := Stop;
    { "nao pode ter 30 mm" nao diz quanto tem }
    if Q.Exact and (Pos(' nao ', Before) > 0) then Continue;
    SetLength(Result, Length(Result) + 1); Result[High(Result)] := Q;
  end;
  { o que vem depois da unica medida tambem diz do que se fala }
  if Length(Result) = 1 then
    for K := From to High(T) do if T[K].Kind = tkWord then AddWord(Result[0].Words, T[K].Plain);
  { "300 mm e 200 mm de largura": sem palavra propria, segue a anterior }
  for K := 1 to High(Result) do if Length(Result[K].Words) = 0 then Result[K].Words := Copy(Result[K - 1].Words);
end;

function AIQuantitiesMeet(const A, B: TAIQuantity): Boolean;
var I: Integer;

  function Fits(L, H: Double): Boolean;
  begin Result := L <= H + Abs(H) * 0.005 + 1E-9; end;

begin
  Result := True;
  if A.Kind <> B.Kind then Exit;
  if (Length(A.Sizes) > 0) or (Length(B.Sizes) > 0) then
  begin
    { caixa com medida solta: nao da para saber qual lado }
    if (Length(A.Sizes) <> Length(B.Sizes)) or not A.Exact or not B.Exact then Exit;
    for I := 0 to High(A.Sizes) do Result := Result and Fits(A.Sizes[I], B.Sizes[I]) and Fits(B.Sizes[I], A.Sizes[I]);
    Exit;
  end;
  if A.HasLow and B.HasHigh then Result := Fits(A.Low, B.High);
  if B.HasLow and A.HasHigh then Result := Result and Fits(B.Low, A.High);
end;

function AIQuantityText(AKind: TAIQuantityKind; AValue: Double): string;
var F: TFormatSettings; V: Double; U: string;
begin
  F := DefaultFormatSettings; F.DecimalSeparator := ','; F.ThousandSeparator := '.';
  V := AValue; U := BASE_NAMES[AKind];
  case AKind of
    aqkMass: if Abs(V) >= 1000 then begin V := V / 1000; U := 'kg'; end;
    aqkTime: if Abs(V) >= 60 then begin V := V / 60; U := 'h'; end;
    aqkMoney: Exit('R$ ' + FormatFloat('0.00', V, F));
    else ;
  end;
  Result := FormatFloat('0.##', V, F) + ' ' + U;
end;

end.
