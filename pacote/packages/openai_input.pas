{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit openai_input;

{$warn 5023 off : no warning about unused units}
interface

uses
  aijoystick, aiinput, aidocumentreader, aipdfinput, aidocxinput, 
  aiexcelinput, aiaudio, aicapturesource, aiwebserver, aisockets, aiserial, 
  ailistserialdevices, aiserialfingerprint, aiemail, aimessenger, aiusb, 
  aiusb_register, aikinect_types, aikinect_backend, aikinect_freenect, 
  aikinect_sdk10, aikinectsensor, aikinectcolor, aikinectdepth, 
  aikinectskeleton, aikinectaudio, aikinectperception, 
  openai_input_paletteicons, aispeakersignature, aichromecdp, 
  LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('aijoystick', @aijoystick.Register);
  RegisterUnit('aiinput', @aiinput.Register);
  RegisterUnit('aidocumentreader', @aidocumentreader.Register);
  RegisterUnit('aipdfinput', @aipdfinput.Register);
  RegisterUnit('aidocxinput', @aidocxinput.Register);
  RegisterUnit('aiexcelinput', @aiexcelinput.Register);
  RegisterUnit('aiaudio', @aiaudio.Register);
  RegisterUnit('aicapturesource', @aicapturesource.Register);
  RegisterUnit('aiwebserver', @aiwebserver.Register);
  RegisterUnit('aisockets', @aisockets.Register);
  RegisterUnit('aiserial', @aiserial.Register);
  RegisterUnit('ailistserialdevices', @ailistserialdevices.Register);
  RegisterUnit('aiemail', @aiemail.Register);
  RegisterUnit('aimessenger', @aimessenger.Register);
  RegisterUnit('aiusb_register', @aiusb_register.Register);
  RegisterUnit('aikinectsensor', @aikinectsensor.Register);
  RegisterUnit('aikinectcolor', @aikinectcolor.Register);
  RegisterUnit('aikinectdepth', @aikinectdepth.Register);
  RegisterUnit('aikinectskeleton', @aikinectskeleton.Register);
  RegisterUnit('aikinectaudio', @aikinectaudio.Register);
  RegisterUnit('aikinectperception', @aikinectperception.Register);
  RegisterUnit('aispeakersignature', @aispeakersignature.Register);
  RegisterUnit('aichromecdp', @aichromecdp.Register);
end;

initialization
  RegisterPackage('openai_input', @Register);
end.
