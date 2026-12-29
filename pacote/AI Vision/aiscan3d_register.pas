unit aiscan3d_register;
{$mode objfpc}{$H+}
interface
procedure Register;
implementation
uses Classes, airgbdscan, aikinect360;
procedure Register;
begin RegisterComponents('AI Vision',[TAIKinect360,TAIRGBDScan]); end;
end.