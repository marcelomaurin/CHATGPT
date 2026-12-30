unit tokenizer;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Contnrs, fpjson, jsonparser, LazUTF8, LResources;

type
  TTokenIDArray = array of Integer;
  TStringDynArray = array of string;

  TBPEPair = record
    First: string;
    Second: string;
  end;

  TTokenItem = class
  private
    FToken: string;
  public
    constructor Create(const AToken: string);
    property Token: string read FToken write FToken;
  end;

  TTokenList = class(TCustomControl)
  private
    FList: TStringList;
    { Suporte BPE (estilo Machadinho) - 100% retrocompativel }
    FBPEVocab: TStringList;
    FBPEVocabHash: TFPHashList;
    FBPEMerges: array of TBPEPair;
    FBPEMergeRank: TFPHashList;
    FBPEVocabSize: Integer;
    FBPEEnabled: Boolean;
    procedure ClearBPE;
    procedure RebuildBPEIndexes;
    function GetBPEVocabCount: Integer;
    function GetBPEMergeCount: Integer;
    function GetBPEToken(Index: Integer): string;
    function EncodeBPEPiece(const APiece: string): TTokenIDArray;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Paint; override;
    { API Legada - preservada integralmente }
    procedure AddToken(const AKey, AToken: string);
    function GetToken(const AKey: string): string;
    procedure LoadFromJSON(const AJSON: string);
    function Find(const AKey: string): string;
    function Count: Integer;
    function Item(Index: Integer): string;
    procedure Encode(List: TStringList);
    function IndexOf(AKey: string): Integer;

    { API BPE (Byte Pair Encoding) }
    class function SplitBPEPieces(const AText: string): TStringDynArray;
    procedure TrainBPE(const AText: string; AVocabSize: Integer = 1024);
    function EncodeBPE(const AText: string): TTokenIDArray;
    function DecodeBPE(const AIds: array of Integer): string;
    function BPEIndexOf(const AToken: string): Integer;
    procedure LoadBPEFromJSON(const AJSON: string);
    procedure LoadBPEFromFile(const AFileName: string);
    procedure SaveBPEToFile(const AFileName: string);

    property BPEVocabCount: Integer read GetBPEVocabCount;
    property BPEMergeCount: Integer read GetBPEMergeCount;
    property BPETokens[Index: Integer]: string read GetBPEToken;
  published
    property BPEVocabSize: Integer read FBPEVocabSize write FBPEVocabSize default 1024;
    property BPEEnabled: Boolean read FBPEEnabled write FBPEEnabled default False;
  end;

procedure Register;

implementation

function IsBPELetterCP(CP: Cardinal): Boolean; inline;
begin
  Result := ((CP >= Ord('A')) and (CP <= Ord('Z'))) or
            ((CP >= Ord('a')) and (CP <= Ord('z'))) or
            ((CP >= $00C0) and (CP <= $00FF));
end;

function IsBPEDigitCP(CP: Cardinal): Boolean; inline;
begin
  Result := (CP >= Ord('0')) and (CP <= Ord('9'));
end;

function IsBPEWhitespaceCP(CP: Cardinal): Boolean; inline;
begin
  Result := (CP = 32) or (CP = 9) or (CP = 10) or (CP = 13) or (CP = $00A0);
end;

function MergeHashKey(const A, B: string): ShortString; inline;
var
  S: string;
begin
  S := A + #1 + B;
  if Length(S) > 255 then
    Result := Copy(S, 1, 255)
  else
    Result := S;
end;

function TTokenList.IndexOf(AKey: string): Integer;
begin
  Result := FList.IndexOf(AKey);  // Retorna a posição da chave na lista ou -1 se não for encontrada
end;


constructor TTokenItem.Create(const AToken: string);
begin
  inherited Create;
  FToken := AToken;
end;

constructor TTokenList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FList := TStringList.Create;
  FList.OwnsObjects := True;
  FBPEVocab := TStringList.Create;
  FBPEVocab.CaseSensitive := True;
  FBPEVocabHash := TFPHashList.Create;
  FBPEMergeRank := TFPHashList.Create;
  FBPEVocabSize := 1024;
  FBPEEnabled := False;
end;

function TTokenList.Count: Integer;
begin
  Result := FList.Count;
end;


destructor TTokenList.Destroy;
begin
  FBPEMergeRank.Free;
  FBPEVocabHash.Free;
  FBPEVocab.Free;
  FList.Free;
  inherited Destroy;
end;

procedure TTokenList.ClearBPE;
begin
  FBPEVocab.Clear;
  FBPEVocabHash.Clear;
  SetLength(FBPEMerges, 0);
  FBPEMergeRank.Clear;
end;

procedure TTokenList.RebuildBPEIndexes;
var
  I: Integer;
  Key: ShortString;
begin
  FBPEVocabHash.Clear;
  for I := 0 to FBPEVocab.Count - 1 do
    if Length(FBPEVocab[I]) <= 255 then
      FBPEVocabHash.Add(FBPEVocab[I], Pointer(PtrInt(I + 1)));

  FBPEMergeRank.Clear;
  for I := 0 to High(FBPEMerges) do
  begin
    Key := MergeHashKey(FBPEMerges[I].First, FBPEMerges[I].Second);
    if FBPEMergeRank.Find(Key) = nil then
      FBPEMergeRank.Add(Key, Pointer(PtrInt(I + 1)));
  end;
end;

function TTokenList.GetBPEVocabCount: Integer;
begin
  Result := FBPEVocab.Count;
end;

function TTokenList.GetBPEMergeCount: Integer;
begin
  Result := Length(FBPEMerges);
end;

function TTokenList.GetBPEToken(Index: Integer): string;
begin
  if (Index >= 0) and (Index < FBPEVocab.Count) then
    Result := FBPEVocab[Index]
  else
    Result := '';
end;

function TTokenList.BPEIndexOf(const AToken: string): Integer;
var
  P: Pointer;
begin
  if Length(AToken) <= 255 then
  begin
    P := FBPEVocabHash.Find(AToken);
    if P <> nil then
      Exit(Integer(PtrInt(P)) - 1);
  end;
  Result := FBPEVocab.IndexOf(AToken);
end;

procedure TTokenList.Paint;
begin
  inherited Paint;
  Canvas.Brush.Color := clRed;
  Canvas.FillRect(ClientRect);
end;

function TTokenList.Item(Index: Integer): string;
begin
  if (Index >= 0) and (Index < FList.Count) then
    Result := FList.Names[Index]
  else
    Result := '';  // Retorna uma string vazia se o índice for inválido
end;


procedure TTokenList.AddToken(const AKey, AToken: string);
begin
  FList.AddObject(AKey, TTokenItem.Create(AToken));
end;

function TTokenList.GetToken(const AKey: string): string;
var
  Index: Integer;
begin
  Index := FList.IndexOf(AKey);
  if Index >= 0 then
    Result := TTokenItem(FList.Objects[Index]).Token
  else
    Result := '';
end;

procedure TTokenList.LoadFromJSON(const AJSON: string);
var
  JSONData: TJSONData;
  JSONObj: TJSONObject;
  JSONArray: TJSONArray;
  i: Integer;
  Key: string;
  TokenObj: TJSONObject;
begin
  JSONData := GetJSON(AJSON);
  try
    if not (JSONData is TJSONObject) then Exit;
    JSONObj := TJSONObject(JSONData);
    { Detecta formato BPE (Machadinho: vocab + fusoes) mantendo total compatibilidade }
    if (JSONObj.Find('vocab') is TJSONArray) and (JSONObj.Find('fusoes') is TJSONArray) then
    begin
      LoadBPEFromJSON(AJSON);
      Exit;
    end;
    for i := 0 to JSONObj.Count - 1 do
    begin
      Key := JSONObj.Names[i];
      JSONArray := JSONObj.Items[i] as TJSONArray;
      TokenObj := JSONArray.Items[0] as TJSONObject;
      AddToken(Key, TokenObj.Strings['token']);
    end;
  finally
    JSONData.Free;
  end;
end;

function TTokenList.Find(const AKey: string): string;
var
  Index: Integer;
begin
  Index := FList.IndexOf(AKey);
  if Index >= 0 then
    Result := TTokenItem(FList.Objects[Index]).Token
  else
    Result := AKey;  // Retorna a própria chave se o token não for encontrado
end;

procedure TTokenList.Encode(List: TStringList);
var
  i, j: Integer;
  Words: TStringList;
  Key: string;
begin
  Words := TStringList.Create;
  try
    for i := 0 to List.Count - 1 do
    begin
      // Divide a string em palavras baseadas em espaços
      ExtractStrings([' '], [], PChar(List[i]), Words);
      for j := 0 to Words.Count - 1 do
      begin
        Key := Words[j];
        if (Key <> '') and (FList.IndexOf(Key) = -1) then  // Verifica se a chave não existe e não é uma string vazia
          AddToken(Key, Key);  // Adiciona a chave com o token sendo igual ao AKey
      end;
    end;
  finally
    Words.Free;
  end;
end;

{ Pré-tokenizador equivalente ao regex PEDACOS do Machadinho:
  r" ?[A-Za-zÀ-ÿ]+| ?[0-9]+| ?[^\sA-Za-zÀ-ÿ0-9]+|\n| +" }
class function TTokenList.SplitBPEPieces(const AText: string): TStringDynArray;
var
  P, PEnd, StartP, NextP: PChar;
  CPLen, NextLen, LCnt, Cap: Integer;
  CP, NextCP: Cardinal;

  procedure Push(AFrom, ATo: PChar);
  var
    S: string;
  begin
    if ATo <= AFrom then Exit;
    SetString(S, AFrom, ATo - AFrom);
    if LCnt >= Cap then
    begin
      if Cap = 0 then Cap := 64 else Cap := Cap * 2;
      SetLength(Result, Cap);
    end;
    Result[LCnt] := S;
    Inc(LCnt);
  end;

begin
  Result := nil;
  if AText = '' then Exit;
  LCnt := 0;
  Cap := 0;
  P := PChar(AText);
  PEnd := P + Length(AText);

  while P < PEnd do
  begin
    StartP := P;
    CP := UTF8CodepointToUnicode(P, CPLen);
    if CPLen <= 0 then
    begin
      Inc(P);
      Continue;
    end;

    if CP = 10 then
    begin
      Inc(P, CPLen);
      Push(StartP, P);
      Continue;
    end;

    if CP = 32 then
    begin
      NextP := P + CPLen;
      if NextP < PEnd then
      begin
        NextCP := UTF8CodepointToUnicode(NextP, NextLen);
        if (NextLen > 0) and (not IsBPEWhitespaceCP(NextCP)) then
        begin
          P := NextP;
          if IsBPELetterCP(NextCP) then
          begin
            while P < PEnd do
            begin
              CP := UTF8CodepointToUnicode(P, CPLen);
              if (CPLen <= 0) or (not IsBPELetterCP(CP)) then Break;
              Inc(P, CPLen);
            end;
          end
          else if IsBPEDigitCP(NextCP) then
          begin
            while P < PEnd do
            begin
              CP := UTF8CodepointToUnicode(P, CPLen);
              if (CPLen <= 0) or (not IsBPEDigitCP(CP)) then Break;
              Inc(P, CPLen);
            end;
          end
          else
          begin
            while P < PEnd do
            begin
              CP := UTF8CodepointToUnicode(P, CPLen);
              if (CPLen <= 0) or IsBPEWhitespaceCP(CP) or IsBPELetterCP(CP) or IsBPEDigitCP(CP) then Break;
              Inc(P, CPLen);
            end;
          end;
          Push(StartP, P);
          Continue;
        end;
      end;
      { Sequencia de espacos }
      while (P < PEnd) and (P^ = ' ') do
        Inc(P);
      Push(StartP, P);
      Continue;
    end;

    if IsBPELetterCP(CP) then
    begin
      while P < PEnd do
      begin
        CP := UTF8CodepointToUnicode(P, CPLen);
        if (CPLen <= 0) or (not IsBPELetterCP(CP)) then Break;
        Inc(P, CPLen);
      end;
      Push(StartP, P);
    end
    else if IsBPEDigitCP(CP) then
    begin
      while P < PEnd do
      begin
        CP := UTF8CodepointToUnicode(P, CPLen);
        if (CPLen <= 0) or (not IsBPEDigitCP(CP)) then Break;
        Inc(P, CPLen);
      end;
      Push(StartP, P);
    end
    else if not IsBPEWhitespaceCP(CP) then
    begin
      while P < PEnd do
      begin
        CP := UTF8CodepointToUnicode(P, CPLen);
        if (CPLen <= 0) or IsBPEWhitespaceCP(CP) or IsBPELetterCP(CP) or IsBPEDigitCP(CP) then Break;
        Inc(P, CPLen);
      end;
      Push(StartP, P);
    end
    else
      Inc(P, CPLen);
  end;

  SetLength(Result, LCnt);
end;

procedure TTokenList.TrainBPE(const AText: string; AVocabSize: Integer);
type
  TSeqItem = record
    Tokens: TStringDynArray;
    Freq: Integer;
  end;
  TPairCount = record
    A, B: string;
    Count: Integer;
  end;
var
  Pieces: TStringDynArray;
  WordHash: TFPHashList;
  Seqs: array of TSeqItem;
  SeqCount, I, J, K, CPLen, CharCount, BestIdx, BestCount: Integer;
  P, PEnd: PChar;
  Ch, BestA, BestB, Merged: string;
  CharList: TStringList;
  Ptr: Pointer;
  PairHash: TFPHashList;
  PairArr: array of TPairCount;
  PairCount: Integer;
  Key: ShortString;
  NewToks: TStringDynArray;
  NewLen, MergeCount: Integer;
begin
  ClearBPE;
  if AVocabSize < 16 then AVocabSize := 16;
  FBPEVocabSize := AVocabSize;

  Pieces := SplitBPEPieces(AText);
  if Length(Pieces) = 0 then Exit;

  WordHash := TFPHashList.Create;
  CharList := TStringList.Create;
  CharList.Sorted := True;
  CharList.Duplicates := dupIgnore;
  CharList.CaseSensitive := True;
  try
    SeqCount := 0;
    SetLength(Seqs, 256);

    { 1. Agrupa pecas unicas e coleta caracteres iniciais }
    for I := 0 to High(Pieces) do
    begin
      if Length(Pieces[I]) <= 255 then
        Ptr := WordHash.Find(Pieces[I])
      else
        Ptr := nil;

      if Ptr <> nil then
      begin
        Inc(Seqs[Integer(PtrInt(Ptr)) - 1].Freq);
      end
      else
      begin
        if SeqCount >= Length(Seqs) then
          SetLength(Seqs, Length(Seqs) * 2);

        { Quebra em codepoints UTF-8 }
        P := PChar(Pieces[I]);
        PEnd := P + Length(Pieces[I]);
        CharCount := 0;
        SetLength(Seqs[SeqCount].Tokens, Length(Pieces[I]));
        while P < PEnd do
        begin
          CPLen := UTF8CodepointSize(P);
          if (CPLen <= 0) or (P + CPLen > PEnd) then CPLen := 1;
          SetString(Ch, P, CPLen);
          Seqs[SeqCount].Tokens[CharCount] := Ch;
          Inc(CharCount);
          CharList.Add(Ch);
          Inc(P, CPLen);
        end;
        SetLength(Seqs[SeqCount].Tokens, CharCount);
        Seqs[SeqCount].Freq := 1;
        if Length(Pieces[I]) <= 255 then
          WordHash.Add(Pieces[I], Pointer(PtrInt(SeqCount + 1)));
        Inc(SeqCount);
      end;
    end;
    SetLength(Seqs, SeqCount);

    for I := 0 to CharList.Count - 1 do
      FBPEVocab.Add(CharList[I]);

    { 2. Loop de fusoes BPE ate completar AVocabSize }
    MergeCount := 0;
    SetLength(FBPEMerges, AVocabSize);
    PairHash := TFPHashList.Create;
    try
      while FBPEVocab.Count < AVocabSize do
      begin
        PairHash.Clear;
        PairCount := 0;
        SetLength(PairArr, 256);

        for I := 0 to SeqCount - 1 do
        begin
          if Length(Seqs[I].Tokens) < 2 then Continue;
          for J := 0 to High(Seqs[I].Tokens) - 1 do
          begin
            Key := MergeHashKey(Seqs[I].Tokens[J], Seqs[I].Tokens[J + 1]);
            Ptr := PairHash.Find(Key);
            if Ptr <> nil then
              Inc(PairArr[Integer(PtrInt(Ptr)) - 1].Count, Seqs[I].Freq)
            else
            begin
              if PairCount >= Length(PairArr) then
                SetLength(PairArr, Length(PairArr) * 2);
              PairArr[PairCount].A := Seqs[I].Tokens[J];
              PairArr[PairCount].B := Seqs[I].Tokens[J + 1];
              PairArr[PairCount].Count := Seqs[I].Freq;
              PairHash.Add(Key, Pointer(PtrInt(PairCount + 1)));
              Inc(PairCount);
            end;
          end;
        end;

        if PairCount = 0 then Break;
        BestIdx := -1;
        BestCount := 1;
        for I := 0 to PairCount - 1 do
          if PairArr[I].Count > BestCount then
          begin
            BestCount := PairArr[I].Count;
            BestIdx := I;
          end;

        if BestIdx < 0 then Break;

        BestA := PairArr[BestIdx].A;
        BestB := PairArr[BestIdx].B;
        Merged := BestA + BestB;

        if MergeCount >= Length(FBPEMerges) then
          SetLength(FBPEMerges, Length(FBPEMerges) * 2);
        FBPEMerges[MergeCount].First := BestA;
        FBPEMerges[MergeCount].Second := BestB;
        Inc(MergeCount);

        if FBPEVocab.IndexOf(Merged) < 0 then
          FBPEVocab.Add(Merged);

        { Aplica a fusao em todas as sequencias }
        for I := 0 to SeqCount - 1 do
        begin
          if Length(Seqs[I].Tokens) < 2 then Continue;
          NewLen := 0;
          SetLength(NewToks, Length(Seqs[I].Tokens));
          K := 0;
          while K < Length(Seqs[I].Tokens) do
          begin
            if (K + 1 < Length(Seqs[I].Tokens)) and
               (Seqs[I].Tokens[K] = BestA) and (Seqs[I].Tokens[K + 1] = BestB) then
            begin
              NewToks[NewLen] := Merged;
              Inc(NewLen);
              Inc(K, 2);
            end
            else
            begin
              NewToks[NewLen] := Seqs[I].Tokens[K];
              Inc(NewLen);
              Inc(K);
            end;
          end;
          if NewLen <> Length(Seqs[I].Tokens) then
          begin
            SetLength(NewToks, NewLen);
            Seqs[I].Tokens := NewToks;
          end;
        end;
      end;
      SetLength(FBPEMerges, MergeCount);
    finally
      PairHash.Free;
    end;

    RebuildBPEIndexes;
    FBPEEnabled := True;
  finally
    CharList.Free;
    WordHash.Free;
  end;
end;

function TTokenList.EncodeBPEPiece(const APiece: string): TTokenIDArray;
var
  S, NextS: TStringDynArray;
  P, PEnd: PChar;
  CPLen, LCnt, K, BestPos, BestRank, Rank, NewLen, Tid: Integer;
  Ch, A, B: string;
  Ptr: Pointer;
begin
  Result := nil;
  if (APiece = '') or (FBPEVocab.Count = 0) then Exit;

  { Divide em codepoints conhecidos }
  P := PChar(APiece);
  PEnd := P + Length(APiece);
  LCnt := 0;
  SetLength(S, Length(APiece));
  while P < PEnd do
  begin
    CPLen := UTF8CodepointSize(P);
    if (CPLen <= 0) or (P + CPLen > PEnd) then CPLen := 1;
    SetString(Ch, P, CPLen);
    if BPEIndexOf(Ch) >= 0 then
    begin
      S[LCnt] := Ch;
      Inc(LCnt);
    end;
    Inc(P, CPLen);
  end;
  SetLength(S, LCnt);
  if LCnt = 0 then Exit;

  { Aplica fusoes na ordem de prioridade aprendida }
  while Length(S) > 1 do
  begin
    BestPos := -1;
    BestRank := MaxInt;
    for K := 0 to High(S) - 1 do
    begin
      Ptr := FBPEMergeRank.Find(MergeHashKey(S[K], S[K + 1]));
      if Ptr <> nil then
      begin
        Rank := Integer(PtrInt(Ptr)) - 1;
        if Rank < BestRank then
        begin
          BestRank := Rank;
          BestPos := K;
        end;
      end;
    end;
    if BestPos < 0 then Break;

    A := S[BestPos];
    B := S[BestPos + 1];
    SetLength(NextS, Length(S));
    NewLen := 0;
    K := 0;
    while K < Length(S) do
    begin
      if (K + 1 < Length(S)) and (S[K] = A) and (S[K + 1] = B) then
      begin
        NextS[NewLen] := A + B;
        Inc(NewLen);
        Inc(K, 2);
      end
      else
      begin
        NextS[NewLen] := S[K];
        Inc(NewLen);
        Inc(K);
      end;
    end;
    SetLength(NextS, NewLen);
    S := NextS;
  end;

  SetLength(Result, Length(S));
  LCnt := 0;
  for K := 0 to High(S) do
  begin
    Tid := BPEIndexOf(S[K]);
    if Tid >= 0 then
    begin
      Result[LCnt] := Tid;
      Inc(LCnt);
    end;
  end;
  SetLength(Result, LCnt);
end;

function TTokenList.EncodeBPE(const AText: string): TTokenIDArray;
var
  Pieces: TStringDynArray;
  SubIds: TTokenIDArray;
  I, J, Total, Cap: Integer;
begin
  Result := nil;
  if (AText = '') or (FBPEVocab.Count = 0) then Exit;
  Pieces := SplitBPEPieces(AText);
  Total := 0;
  Cap := 64;
  SetLength(Result, Cap);
  for I := 0 to High(Pieces) do
  begin
    SubIds := EncodeBPEPiece(Pieces[I]);
    for J := 0 to High(SubIds) do
    begin
      if Total >= Cap then
      begin
        Cap := Cap * 2;
        SetLength(Result, Cap);
      end;
      Result[Total] := SubIds[J];
      Inc(Total);
    end;
  end;
  SetLength(Result, Total);
end;

function TTokenList.DecodeBPE(const AIds: array of Integer): string;
var
  I, Id: Integer;
begin
  Result := '';
  for I := 0 to High(AIds) do
  begin
    Id := AIds[I];
    if (Id >= 0) and (Id < FBPEVocab.Count) then
      Result := Result + FBPEVocab[Id];
  end;
end;

procedure TTokenList.LoadBPEFromJSON(const AJSON: string);
var
  Data: TJSONData;
  Obj: TJSONObject;
  VocabArr, FusoesArr, PairArr: TJSONArray;
  I: Integer;
begin
  ClearBPE;
  Data := GetJSON(AJSON);
  try
    if not (Data is TJSONObject) then Exit;
    Obj := TJSONObject(Data);
    VocabArr := Obj.Find('vocab') as TJSONArray;
    if VocabArr <> nil then
    begin
      FBPEVocab.Capacity := VocabArr.Count;
      for I := 0 to VocabArr.Count - 1 do
        FBPEVocab.Add(VocabArr.Strings[I]);
      FBPEVocabSize := FBPEVocab.Count;
    end;

    FusoesArr := Obj.Find('fusoes') as TJSONArray;
    if FusoesArr <> nil then
    begin
      SetLength(FBPEMerges, FusoesArr.Count);
      for I := 0 to FusoesArr.Count - 1 do
      begin
        PairArr := FusoesArr.Arrays[I];
        if (PairArr <> nil) and (PairArr.Count >= 2) then
        begin
          FBPEMerges[I].First := PairArr.Strings[0];
          FBPEMerges[I].Second := PairArr.Strings[1];
        end;
      end;
    end;
    RebuildBPEIndexes;
    FBPEEnabled := FBPEVocab.Count > 0;
  finally
    Data.Free;
  end;
end;

procedure TTokenList.LoadBPEFromFile(const AFileName: string);
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(AFileName);
    LoadBPEFromJSON(SL.Text);
  finally
    SL.Free;
  end;
end;

procedure TTokenList.SaveBPEToFile(const AFileName: string);
var
  Root: TJSONObject;
  VocabArr, FusoesArr, PairArr: TJSONArray;
  I: Integer;
  SL: TStringList;
begin
  Root := TJSONObject.Create;
  try
    VocabArr := TJSONArray.Create;
    for I := 0 to FBPEVocab.Count - 1 do
      VocabArr.Add(FBPEVocab[I]);
    Root.Add('vocab', VocabArr);

    FusoesArr := TJSONArray.Create;
    for I := 0 to High(FBPEMerges) do
    begin
      PairArr := TJSONArray.Create;
      PairArr.Add(FBPEMerges[I].First);
      PairArr.Add(FBPEMerges[I].Second);
      FusoesArr.Add(PairArr);
    end;
    Root.Add('fusoes', FusoesArr);

    SL := TStringList.Create;
    try
      SL.Text := Root.AsJSON;
      SL.SaveToFile(AFileName);
    finally
      SL.Free;
    end;
  finally
    Root.Free;
  end;
end;

procedure Register;
begin
  RegisterComponents('AI Core', [TTokenList]);
end;

initialization
  {$I tokenizer_icon.lrs}

end.

