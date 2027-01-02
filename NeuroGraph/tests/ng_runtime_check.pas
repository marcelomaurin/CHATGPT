program ng_runtime_check;

{$mode objfpc}{$H+}
{$ifdef windows}{$apptype console}{$endif}

uses SysUtils, airuntimepaths, ngperfil;

var U, M, T, ID, SavedFile: string;
    G: TGUID;
begin
  try
    if (ParamCount = 0) or (ParamStr(1) = '--check-ssl') then
    begin
      WriteLn('Checking OpenSSL');
      if not AIEnsureOpenSSLRuntimeLoaded(ExtractFilePath(ParamStr(0))) then
        Halt(2);
      WriteLn('OpenSSL OK');
    end;
    if (ParamCount = 0) or (ParamStr(1) = '--check-profile') then
    begin
      WriteLn('Checking encrypted provider profile');
      if CreateGUID(G) <> 0 then Halt(3);
      ID := 'autoteste-' + GUIDToString(G);
      SavedFile := IncludeTrailingPathDelimiter(GetEnvironmentVariable('LOCALAPPDATA')) +
        'Maurinsoft' + DirectorySeparator + 'NeuroGraph' + DirectorySeparator + ID + '.dat';
      try
        U := 'http://localhost:11434';
        M := 'teste';
        T := 'teste-ficticio';
        if not Perfil(ID, True, U, M, T) then raise Exception.Create('Profile write failed');
        U := ''; M := ''; T := '';
        if not Perfil(ID, False, U, M, T) or
          (U <> 'http://localhost:11434') or (M <> 'teste') or
          (T <> 'teste-ficticio') then raise Exception.Create('Profile round-trip failed');
      finally
        DeleteFile(SavedFile);
        DeleteFile(SavedFile + '.tmp');
      end;
      WriteLn('Encrypted profile OK');
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      Halt(5);
    end;
  end;
end.
