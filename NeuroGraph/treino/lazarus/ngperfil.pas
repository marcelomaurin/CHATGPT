unit ngperfil;
{$mode objfpc}{$H+}
interface
uses SysUtils, Classes;
function Perfil(const id:string; gravar:Boolean; var url,modelo,chave:string):Boolean;
implementation
{$ifdef windows}
uses Windows, fpjson, jsonparser;
type TBlobNG=record
  n:DWORD;
  p:PByte;
end;
function Protect(var src:TBlobNG; descr:pointer; var extra:TBlobNG; r,p:pointer; flags:DWORD; var dst:TBlobNG):LongBool;stdcall;external 'crypt32.dll' name 'CryptProtectData';
function Unprotect(var src:TBlobNG; descr:pointer; var extra:TBlobNG; r,p:pointer; flags:DWORD; var dst:TBlobNG):LongBool;stdcall;external 'crypt32.dll' name 'CryptUnprotectData';

function Perfil(const id:string; gravar:Boolean; var url,modelo,chave:string):Boolean;
var a,b,c:TBlobNG; arq,txt,raiz:string; f:TFileStream; obj:TJSONObject; d:TJSONData;
begin
  Result:=False;
  raiz:=SysUtils.GetEnvironmentVariable('LOCALAPPDATA');
  if raiz='' then raise Exception.Create('LOCALAPPDATA indisponível.');
  raiz:=raiz+'\Maurinsoft\NeuroGraph\';
  arq:=raiz+id+'.dat';
  c.n:=Length(id); c.p:=PByte(PChar(id));
  if gravar then begin
    if not ForceDirectories(raiz) then RaiseLastOSError;
    obj:=TJSONObject.Create(['url',url,'modelo',modelo,'token',chave]);
    try txt:=obj.AsJSON finally obj.Free end;
    a.n:=Length(txt); a.p:=PByte(PChar(txt));
    if not Protect(a,nil,c,nil,nil,1,b) then RaiseLastOSError;
    try
      f:=TFileStream.Create(arq+'.tmp',fmCreate);
      try f.WriteBuffer(b.p^,b.n) finally f.Free end;
      if not MoveFileExW(PWideChar(UTF8Decode(arq+'.tmp')),PWideChar(UTF8Decode(arq)),9) then RaiseLastOSError;
    finally LocalFree(HLOCAL(b.p)) end;
  end else begin
    if not FileExists(arq) then Exit;
    f:=TFileStream.Create(arq,fmOpenRead or fmShareDenyWrite);
    try
      if (f.Size<=0) or (f.Size>1048576) then raise Exception.Create('Perfil inválido.');
      SetLength(txt,f.Size); f.ReadBuffer(txt[1],Length(txt));
    finally f.Free end;
    a.n:=Length(txt); a.p:=PByte(PChar(txt));
    if not Unprotect(a,nil,c,nil,nil,1,b) then RaiseLastOSError;
    try SetString(txt,PChar(b.p),b.n) finally LocalFree(HLOCAL(b.p)) end;
    d:=GetJSON(txt);
    try
      obj:=d as TJSONObject;
      url:=obj.Get('url',''); modelo:=obj.Get('modelo',''); chave:=obj.Get('token','');
    finally d.Free end;
  end;
  Result:=True;
end;
{$else}
function Perfil(const id:string; gravar:Boolean; var url,modelo,chave:string):Boolean;
begin
  Result:=False;
  if gravar then raise Exception.Create('Use as variáveis de ambiente nesta plataforma.');
end;
{$endif}
end.
