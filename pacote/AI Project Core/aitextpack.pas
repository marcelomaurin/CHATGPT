unit aitextpack;

{ AI Project Core - texto compactado para guardar dentro de um JSON.
  Formato: zb1:<sha1 do texto>:<zlib em base64>. A impressao e conferida na
  volta: texto cortado ou alterado e recusado, nunca devolvido pela metade. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

function AIPackText(const AText: string): string;
function AITryUnpackText(const APacked: string; out AText, AErr: string): Boolean;

implementation

uses
  zstream, base64, sha1;

const
  PREFIX = 'zb1:';
  MAX_TEXT = 256 * 1024 * 1024;

function AIPackText(const AText: string): string;
var M: TStringStream; Z: TCompressionStream;
begin
  M := TStringStream.Create('');
  try
    Z := TCompressionStream.Create(clMax, M);
    try
      if AText <> '' then Z.WriteBuffer(AText[1], Length(AText));
    finally
      Z.Free;
    end;
    Result := PREFIX + SHA1Print(SHA1String(AText)) + ':' + EncodeStringBase64(M.DataString);
  finally
    M.Free;
  end;
end;

function AITryUnpackText(const APacked: string; out AText, AErr: string): Boolean;
var
  M, OutS: TStringStream;
  Z: TDecompressionStream;
  Buf: array[0..32767] of Byte;
  N, P: Integer;
  Hash, Body: string;
begin
  Result := False;
  AText := '';
  AErr := 'copia compactada invalida';
  if Copy(APacked, 1, Length(PREFIX)) <> PREFIX then Exit;
  Body := Copy(APacked, Length(PREFIX) + 1, MaxInt);
  P := Pos(':', Body);
  if P <> 41 then Exit;
  Hash := Copy(Body, 1, 40);
  try
    M := TStringStream.Create(DecodeStringBase64(Copy(Body, 42, MaxInt), True));
    OutS := TStringStream.Create('');
    try
      Z := TDecompressionStream.Create(M);
      try
        repeat
          N := Z.Read(Buf, SizeOf(Buf));
          if N > 0 then OutS.WriteBuffer(Buf, N);
          if OutS.Size > MAX_TEXT then
          begin
            AErr := 'copia compactada grande demais';
            Exit;
          end;
        until N <= 0;
      finally
        Z.Free;
      end;
      if not SameText(SHA1Print(SHA1String(OutS.DataString)), Hash) then
      begin
        AErr := 'copia compactada danificada';
        Exit;
      end;
      AText := OutS.DataString;
      AErr := '';
      Result := True;
    finally
      OutS.Free;
      M.Free;
    end;
  except
    on E: Exception do AErr := 'copia compactada danificada: ' + E.Message;
  end;
end;

end.
