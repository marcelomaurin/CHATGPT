program neurograph_studio;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, ustudio, SysUtils, airuntimepaths, ngperfil;
var u,m,t:string;

begin
  if ParamStr(1)='--check-ssl' then begin
    if not AIEnsureOpenSSLRuntimeLoaded(ExtractFilePath(ParamStr(0))) then Halt(2);
    Halt(0);
  end;
  if ParamStr(1)='--check-profile' then begin
    u:='http://localhost:11434'; m:='teste'; t:='teste-ficticio';
    if not Perfil('autoteste',True,u,m,t) then Halt(3);
    u:='';m:='';t:='';
    if not Perfil('autoteste',False,u,m,t) or (u<>'http://localhost:11434') or (m<>'teste') or (t<>'teste-ficticio') then Halt(4);
    DeleteFile(GetEnvironmentVariable('LOCALAPPDATA')+'\Maurinsoft\NeuroGraph\autoteste.dat');
    Halt(0);
  end;
  RequireDerivedFormResource := False;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'NeuroGraph Studio';
  Application.CreateForm(TfrmStudio, frmStudio);
  Application.Run;
end.
