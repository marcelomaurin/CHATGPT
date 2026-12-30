program test_provedores;
{$mode objfpc}{$H+}{$C+}
uses Classes, SysUtils, aillmmodelcatalog, aiimagemodelcatalog, aiimageproviders,
     aisoundmodelcatalog, aivideomodelcatalog;
var P, M: TStringList; K: TAIImageProviderKind; I: Integer; A: TAILLMModelInfo;
begin
 P:=TStringList.Create; M:=TStringList.Create;
 try
  GetAILLMProviders(P);
  writeln('Texto ',P.Count); Assert(P.Count=19);
  for I:=0 to P.Count-1 do begin
    GetAILLMModelsForProvider(P[I],M);
    Assert(M.Count>0,P[I]);
    Assert(FindAILLMModel(P[I],GetAILLMDefaultModel(P[I]),A),P[I]);
  end;
  Assert(GetAILLMDefaultModel('Ollama')=GetAILLMDefaultModel('Local'));
  Assert(GetAILLMDefaultModel('ChatGPT (conta)')=GetAILLMDefaultModel('Codex'));
  GetAIImageProviders(P); writeln('Imagem ',P.Count); Assert(P.Count=8);
  for K:=Low(K) to High(K) do begin
    Assert(P.IndexOf(AIImageProviderKindName(K))>=0);
    Assert(TAIImageProviderFactory.KindFromName(AIImageProviderKindName(K))=K);
    Assert(GetAIImageDefaultModel(AIImageProviderKindName(K))<>'');
  end;
  Assert(TAIImageProviderFactory.KindFromName('Black Forest Labs')=imgBlackForestLabs);
  Assert(TAIImageProviderFactory.CreateProvider(imgBlackForestLabs).GetProviderID='bfl-flux');
  GetAISoundProviders(P); writeln('Audio ',P.Count); Assert(P.Count=16);
  for I:=0 to P.Count-1 do Assert(GetAISoundDefaultModel(P[I])<>'',P[I]);
  GetAIVideoProviders(P); writeln('Video ',P.Count); Assert(P.Count=6);
  GetAIVideoProviders(P,True); Assert(P.Count=8);
  writeln('OK');
 finally P.Free;M.Free end;
end.
