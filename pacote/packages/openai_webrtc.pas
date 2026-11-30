{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit openai_webrtc;

{$warn 5023 off : no warning about unused units}
interface

uses
  aiwebrtc_libdatachannel, aiwebrtc_client, aibroadcast_client, aiwebm_media, openai_webrtc_paletteicons,
  LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('aiwebrtc_client', @aiwebrtc_client.Register);
  RegisterUnit('aibroadcast_client', @aibroadcast_client.Register);
  RegisterUnit('aiwebm_media', @aiwebm_media.Register);
end;

initialization
  RegisterPackage('openai_webrtc', @Register);
end.
