{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit openai_core;

{$warn 5023 off : no warning about unused units}
interface

uses
  funcoes, aibase, airagbridge, aitracebridge, aillmproviders, 
  aillmlocalcli, aicodexbridge, aiantigravitybridge, aillmmodelcatalog, aicapabilities, aimodelrouter, 
  aiunifiedllm, aiplatform, airuntimepaths, ailibraryloader, aiprocessrunner, 
  aimodelmanager, chatgpt, tokenizer, aicodeassistant, aipromptbuilder, 
  aimodelregistry, DBTokenList, GroupResponse, iaschedule, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('aimodelrouter', @aimodelrouter.Register);
  RegisterUnit('aiunifiedllm', @aiunifiedllm.Register);
  RegisterUnit('chatgpt', @chatgpt.Register);
  RegisterUnit('tokenizer', @tokenizer.Register);
  RegisterUnit('aicodeassistant', @aicodeassistant.Register);
  RegisterUnit('aipromptbuilder', @aipromptbuilder.Register);
  RegisterUnit('aimodelregistry', @aimodelregistry.Register);
  RegisterUnit('DBTokenList', @DBTokenList.Register);
  RegisterUnit('GroupResponse', @GroupResponse.Register);
  RegisterUnit('iaschedule', @iaschedule.Register);
end;

initialization
  RegisterPackage('openai_core', @Register);
end.
