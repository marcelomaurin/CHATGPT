unit aiposprinter;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, serial, sockets,
  {$IFDEF WIN32}
  winsock2
  {$ELSE}
    {$IFDEF WIN64}
    winsock2
    {$ELSE}
    netdb
    {$ENDIF}
  {$ENDIF}
  , LResources, imp_generico, imp_elgini9, imp_qr203, imp_elginl42dt;

type
  { piUsb: envio RAW direto ao dispositivo de impressão USB (classe USB Printer,
    driver usbprint.sys no Windows; /dev/usb/lp* no Linux), sem passar pelo
    spooler. É o caminho das térmicas chinesas 58/80 mm (ESC/POS). }
  TPrinterInterface = (piSerial, piEthernet, piUsb);
  TPrinterModel = (pmElginI9, pmQR203, pmElginL42DT);

  { Porta de impressão USB encontrada no sistema. }
  TUsbPrinterPort = record
    Port: string;        // ex.: 'USB002' (Windows) ou '/dev/usb/lp0' (Linux)
    Description: string; // descrição informada pelo dispositivo
    HardwareId: string;  // ex.: 'VID_0416&PID_5011'
    DevicePath: string;  // caminho aberto para envio RAW
    Connected: Boolean;  // dispositivo presente agora
  end;
  TUsbPrinterPortArray = array of TUsbPrinterPort;

  { TAIPOSPrinter }

  TAIPOSPrinter = class(TComponent)
  private
    FPrompt: string;
    FInterfaceType: TPrinterInterface;
    FPrinterModel: TPrinterModel;
    FDeviceName: string; // e.g., 'COM1' or '/dev/ttyUSB0' for Serial
    FHost: string;       // e.g., '192.168.1.100' for Ethernet
    FPort: Integer;      // default 9100 for raw socket
    FPrinterName: string; // ppNative: Windows/LCL installed printer name ('' = default printer)
    FSerialBaud: Integer;
    FSerialHandle: TSerialHandle;
    FSocket: TSocket;
    FUsbHandle: THandle;
    FUsbTimeoutMs: Cardinal;
    FActive: Boolean;
    FLastError: string;
    FDriver: TIMP_GENERICO;
    FProtocol: TPrinterProtocol;
    FPageLines: TStringList;
    
    procedure SetActive(AValue: Boolean);
    procedure SetPrinterModel(AValue: TPrinterModel);
    procedure SetProtocol(AValue: TPrinterProtocol);
    function ResolveHost(const AHost: string; var AAddr): Boolean;
    procedure InitDriver;
    function OpenUsb: Boolean;
    procedure CloseUsb;
    function WriteUsb(const ABytes: array of Byte): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    
    // Lists the printers installed in the OS (used by ppNative / PrinterName)
    class procedure ListInstalledPrinters(AList: TStrings);
    class function DefaultPrinterName: string;
    // Lists the USB printing ports (used by piUsb / DeviceName)
    class function EnumUsbPrinterPorts: TUsbPrinterPortArray;
    class procedure ListUsbPrinterPorts(AList: TStrings);

    function OpenConnection: Boolean;
    procedure CloseConnection;
    function SendRawBytes(const ABytes: array of Byte): Boolean;
    function SendRawString(const AStr: string): Boolean;
    
    // Page lines clearing
    procedure ClearPage;
    
    function PrintText(const AText: string): Boolean;
    function PrintTextLine(const AText: string): Boolean;
    function SetBold(const ABold: Boolean): Boolean;
    function SetNormal: Boolean;
    function SetDoubleText: Boolean;
    function SetUnderline(const AUnderline: Boolean): Boolean;
    function AlignCenter: Boolean;
    function AlignLeft: Boolean;
    function AlignRight: Boolean;
    // Guilhotina / print trigger
    function CutPaper: Boolean;
    function OpenDrawer: Boolean;
    function PrintBarcode(const ACode: string; H: Byte = 80; R: Byte = 3; I: Byte = 2): Boolean;
    function PrintQRCode(const ACode: string): Boolean;
    function Beep: Boolean;
  published
    property Prompt: string read FPrompt write FPrompt;
    property InterfaceType: TPrinterInterface read FInterfaceType write FInterfaceType default piSerial;
    property PrinterModel: TPrinterModel read FPrinterModel write SetPrinterModel default pmElginI9;
    property Protocol: TPrinterProtocol read FProtocol write SetProtocol default ppEscPos;
    // piSerial: 'COM1' / '/dev/ttyUSB0'; piUsb: 'USB002' (porta listada) ou caminho do dispositivo
    property DeviceName: string read FDeviceName write FDeviceName;
    // piUsb: tempo máximo de espera de cada envio (impressora sem papel / desligada)
    property UsbTimeoutMs: Cardinal read FUsbTimeoutMs write FUsbTimeoutMs default 5000;
    property Host: string read FHost write FHost;
    property Port: Integer read FPort write FPort default 9100;
    // Used only with Protocol = ppNative ("Windows default"): printer chosen by name
    property PrinterName: string read FPrinterName write FPrinterName;
    property SerialBaud: Integer read FSerialBaud write FSerialBaud default 9600;
    property Active: Boolean read FActive write SetActive default False;
    property LastError: string read FLastError;
  end;

procedure Register;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows, Registry,
  {$ENDIF}
  Printers;

{$IFDEF MSWINDOWS}
const
  { GUID_DEVINTERFACE_USBPRINT: interface publicada pelo usbprint.sys. }
  USBPRINT_CLASS_KEY =
    'SYSTEM\CurrentControlSet\Control\DeviceClasses\{28d78fad-5a12-11d1-ae5b-0000f803a8c2}';
{$ENDIF}

const
  USB_INVALID_HANDLE = THandle(-1);
  USB_CHUNK = 4096;

function ExtrairHardwareId(const AChave: string): string;
var
  P: Integer;
  S: string;
begin
  // '##?#USB#VID_0416&PID_5011#Printer#<guid>' -> 'VID_0416&PID_5011'
  Result := '';
  P := Pos('USB#', UpperCase(AChave));
  if P = 0 then Exit;
  S := Copy(AChave, P + 4, MaxInt);
  P := Pos('#', S);
  if P > 0 then
    Result := Copy(S, 1, P - 1);
end;

procedure Register;
begin
  RegisterComponents('AI Communication', [TAIPOSPrinter]);
end;

{ TAIPOSPrinter }

constructor TAIPOSPrinter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPrompt := 'Component TAIPOSPrinter handles ESC/POS receipt printers via serial, ethernet sockets or direct USB.';
  FInterfaceType := piSerial;
  FPrinterModel := pmElginI9;
  FProtocol := ppEscPos;
  FPageLines := TStringList.Create;
  FDeviceName := 'COM1';
  FHost := '192.168.1.100';
  FPort := 9100;
  FPrinterName := '';
  FSerialBaud := 9600;
  FSerialHandle := 0;
  FSocket := TSocket(-1);
  FUsbHandle := USB_INVALID_HANDLE;
  FUsbTimeoutMs := 5000;
  FActive := False;
  FLastError := '';
  FDriver := nil;
  InitDriver;
end;

destructor TAIPOSPrinter.Destroy;
begin
  CloseConnection;
  if Assigned(FDriver) then
    FDriver.Free;
  FPageLines.Free;
  inherited Destroy;
end;

procedure TAIPOSPrinter.InitDriver;
begin
  if Assigned(FDriver) then
  begin
    FDriver.Free;
    FDriver := nil;
  end;
  case FPrinterModel of
    pmElginI9:      FDriver := TIMP_ELGINI9.Create;
    pmQR203:        FDriver := TIMP_QR203.Create;
    pmElginL42DT:   FDriver := TIMP_ELGINL42DT.Create;
  end;
  if Assigned(FDriver) then
    FDriver.Protocol := FProtocol;
end;

procedure TAIPOSPrinter.SetProtocol(AValue: TPrinterProtocol);
begin
  if FProtocol = AValue then Exit;
  FProtocol := AValue;
  if Assigned(FDriver) then
    FDriver.Protocol := FProtocol;
end;

procedure TAIPOSPrinter.SetPrinterModel(AValue: TPrinterModel);
begin
  if FPrinterModel = AValue then Exit;
  FPrinterModel := AValue;
  InitDriver;
end;

function TAIPOSPrinter.ResolveHost(const AHost: string; var AAddr): Boolean;
var
  AddrVal: Cardinal;
  {$IFDEF WIN32}
  HostEnt: PHostEnt;
  {$ELSE}
    {$IFDEF WIN64}
    HostEnt: PHostEnt;
    {$ELSE}
    HostEnt: THostEntry;
    {$ENDIF}
  {$ENDIF}
begin
  Result := False;
  AddrVal := 0;
  Move(StrToNetAddr(AHost), AddrVal, 4);
  if AddrVal <> 0 then
  begin
    Move(AddrVal, AAddr, 4);
    Exit(True);
  end;
    
  {$IFDEF WIN32}
  HostEnt := gethostbyname(PChar(AHost));
  if HostEnt <> nil then
  begin
    Move(HostEnt^.h_addr_list^^, AAddr, 4);
    Result := True;
  end;
  {$ELSE}
    {$IFDEF WIN64}
    HostEnt := gethostbyname(PChar(AHost));
    if HostEnt <> nil then
    begin
      Move(HostEnt^.h_addr_list^^, AAddr, 4);
      Result := True;
    end;
    {$ELSE}
    if netdb.ResolveHostByName(AHost, HostEnt) then
    begin
      Move(HostEnt.Addr, AAddr, SizeOf(TInAddr));
      Result := True;
    end;
    {$ENDIF}
  {$ENDIF}
end;

procedure TAIPOSPrinter.SetActive(AValue: Boolean);
begin
  if FActive = AValue then Exit;
  if AValue then
    OpenConnection
  else
    CloseConnection;
end;

class procedure TAIPOSPrinter.ListInstalledPrinters(AList: TStrings);
begin
  if AList = nil then Exit;
  AList.Clear;
  try
    AList.Assign(Printer.Printers);
  except
    AList.Clear; // no spooler / no printers installed
  end;
end;

class function TAIPOSPrinter.DefaultPrinterName: string;
begin
  Result := '';
  try
    if (Printer.PrinterIndex >= 0) and (Printer.PrinterIndex < Printer.Printers.Count) then
      Result := Printer.Printers[Printer.PrinterIndex];
  except
    Result := '';
  end;
end;

class function TAIPOSPrinter.EnumUsbPrinterPorts: TUsbPrinterPortArray;
{$IFDEF MSWINDOWS}
var
  Reg: TRegistry;
  Chaves: TStringList;
  I, N, NumPorta: Integer;
  Base, Ref: string;
  Item: TUsbPrinterPort;
  Tmp: TUsbPrinterPort;
  J: Integer;
begin
  Result := nil;
  Reg := TRegistry.Create(KEY_READ);
  Chaves := TStringList.Create;
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if not Reg.OpenKeyReadOnly(USBPRINT_CLASS_KEY) then Exit;
    Reg.GetKeyNames(Chaves);
    Reg.CloseKey;
    for I := 0 to Chaves.Count - 1 do
    begin
      Ref := USBPRINT_CLASS_KEY + '\' + Chaves[I] + '\#';
      Item := Default(TUsbPrinterPort);
      Item.HardwareId := ExtrairHardwareId(Chaves[I]);
      { '##?#USB#...' é o link simbólico '\\?\USB#...' com '\' trocado por '#'. }
      if Copy(Chaves[I], 1, 4) = '##?#' then
        Item.DevicePath := '\\?\' + Copy(Chaves[I], 5, MaxInt);
      if Reg.OpenKeyReadOnly(Ref) then
      begin
        if Reg.ValueExists('SymbolicLink') and (Reg.ReadString('SymbolicLink') <> '') then
          Item.DevicePath := Reg.ReadString('SymbolicLink');
        Reg.CloseKey;
      end;
      if Item.DevicePath = '' then Continue;
      if Reg.OpenKeyReadOnly(Ref + '\Device Parameters') then
      begin
        Base := 'USB';
        NumPorta := 0;
        if Reg.ValueExists('Base Name') then
          Base := Reg.ReadString('Base Name');
        if Reg.ValueExists('Port Number') then
          NumPorta := Reg.ReadInteger('Port Number');
        if Reg.ValueExists('Port Description') then
          Item.Description := Reg.ReadString('Port Description');
        Reg.CloseKey;
        if NumPorta > 0 then
          Item.Port := Base + Format('%.3d', [NumPorta]);
      end;
      if Item.Port = '' then
        Item.Port := 'USB:' + Item.HardwareId;
      { A subchave volátil 'Control' (Linked = 1) só existe com o dispositivo presente. }
      if Reg.OpenKeyReadOnly(Ref + '\Control') then
      begin
        Item.Connected := (not Reg.ValueExists('Linked')) or (Reg.ReadInteger('Linked') <> 0);
        Reg.CloseKey;
      end;
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := Item;
    end;
    { Conectadas primeiro; depois por nome da porta. }
    for I := 1 to High(Result) do
    begin
      Tmp := Result[I];
      J := I - 1;
      while (J >= 0) and ((Ord(Result[J].Connected) < Ord(Tmp.Connected)) or
        ((Result[J].Connected = Tmp.Connected) and (CompareText(Result[J].Port, Tmp.Port) > 0))) do
      begin
        Result[J + 1] := Result[J];
        Dec(J);
      end;
      Result[J + 1] := Tmp;
    end;
  finally
    Chaves.Free;
    Reg.Free;
  end;
end;
{$ELSE}
var
  SR: TSearchRec;
  N: Integer;
begin
  Result := nil;
  if FindFirst('/dev/usb/lp*', faAnyFile, SR) = 0 then
  try
    repeat
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N].Port := '/dev/usb/' + SR.Name;
      Result[N].DevicePath := Result[N].Port;
      Result[N].Description := 'USB printer';
      Result[N].HardwareId := '';
      Result[N].Connected := True;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;
{$ENDIF}

class procedure TAIPOSPrinter.ListUsbPrinterPorts(AList: TStrings);
var
  Portas: TUsbPrinterPortArray;
  I: Integer;
  S: string;
begin
  if AList = nil then Exit;
  AList.Clear;
  Portas := EnumUsbPrinterPorts;
  for I := 0 to High(Portas) do
  begin
    S := Portas[I].Port;
    if Portas[I].Description <> '' then
      S := S + ' - ' + Portas[I].Description;
    if not Portas[I].Connected then
      S := S + ' (disconnected)';
    AList.Add(S);
  end;
end;

function TAIPOSPrinter.OpenUsb: Boolean;
var
  Portas: TUsbPrinterPortArray;
  Caminho: string;
  I: Integer;
begin
  Result := False;
  Caminho := '';
  if (Pos('\', FDeviceName) > 0) or (Pos('/', FDeviceName) > 0) then
    Caminho := FDeviceName
  else
  begin
    Portas := EnumUsbPrinterPorts;
    for I := 0 to High(Portas) do
      if SameText(Portas[I].Port, Trim(FDeviceName)) then
      begin
        if not Portas[I].Connected then
        begin
          FLastError := 'USB printer on ' + FDeviceName + ' is not connected (check cable and power).';
          Exit;
        end;
        Caminho := Portas[I].DevicePath;
        Break;
      end;
  end;
  if Caminho = '' then
  begin
    FLastError := 'USB printing port not found: ' + FDeviceName;
    Exit;
  end;
  {$IFDEF MSWINDOWS}
  FUsbHandle := CreateFileW(PWideChar(UnicodeString(Caminho)), GENERIC_WRITE,
    FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0);
  if FUsbHandle = INVALID_HANDLE_VALUE then
  begin
    FUsbHandle := USB_INVALID_HANDLE;
    FLastError := 'Failed to open USB printer on ' + FDeviceName + ': ' +
      SysErrorMessage(GetLastError);
    Exit;
  end;
  {$ELSE}
  FUsbHandle := THandle(FileOpen(Caminho, fmOpenWrite));
  if FUsbHandle = USB_INVALID_HANDLE then
  begin
    FLastError := 'Failed to open USB printer on ' + Caminho;
    Exit;
  end;
  {$ENDIF}
  Result := True;
end;

procedure TAIPOSPrinter.CloseUsb;
begin
  if FUsbHandle = USB_INVALID_HANDLE then Exit;
  {$IFDEF MSWINDOWS}
  CloseHandle(FUsbHandle);
  {$ELSE}
  FileClose(FUsbHandle);
  {$ENDIF}
  FUsbHandle := USB_INVALID_HANDLE;
end;

function TAIPOSPrinter.WriteUsb(const ABytes: array of Byte): Boolean;
var
  Offset, Tam: Integer;
  {$IFDEF MSWINDOWS}
  Ov: TOverlapped;
  Escritos: DWORD;
  Ok: Boolean;
  {$ENDIF}
begin
  Result := False;
  if FUsbHandle = USB_INVALID_HANDLE then Exit;
  Offset := 0;
  while Offset < Length(ABytes) do
  begin
    Tam := Length(ABytes) - Offset;
    if Tam > USB_CHUNK then Tam := USB_CHUNK;
    {$IFDEF MSWINDOWS}
    { Escrita sobreposta com limite de tempo: sem papel ou desligada, a
      impressora USB pode segurar a escrita indefinidamente. }
    FillChar(Ov, SizeOf(Ov), 0);
    Ov.hEvent := CreateEvent(nil, True, False, nil);
    try
      Escritos := 0;
      Ok := WriteFile(FUsbHandle, ABytes[Offset], Tam, Escritos, @Ov);
      if not Ok then
      begin
        if GetLastError <> ERROR_IO_PENDING then
        begin
          FLastError := 'USB Write Error: ' + SysErrorMessage(GetLastError);
          Exit;
        end;
        if WaitForSingleObject(Ov.hEvent, FUsbTimeoutMs) <> WAIT_OBJECT_0 then
        begin
          CancelIo(FUsbHandle);
          GetOverlappedResult(FUsbHandle, Ov, Escritos, True);
          FLastError := 'USB Write Error: timeout (printer offline, out of paper or cover open).';
          Exit;
        end;
      end;
      if not GetOverlappedResult(FUsbHandle, Ov, Escritos, False) then
      begin
        FLastError := 'USB Write Error: ' + SysErrorMessage(GetLastError);
        Exit;
      end;
    finally
      CloseHandle(Ov.hEvent);
    end;
    if Integer(Escritos) <> Tam then
    begin
      FLastError := 'USB Write Error: did not write all bytes.';
      Exit;
    end;
    {$ELSE}
    if FileWrite(FUsbHandle, ABytes[Offset], Tam) <> Tam then
    begin
      FLastError := 'USB Write Error: did not write all bytes.';
      Exit;
    end;
    {$ENDIF}
    Inc(Offset, Tam);
  end;
  Result := True;
end;

function TAIPOSPrinter.OpenConnection: Boolean;
var
  Addr: TInetSockAddr;
  Res: Integer;
begin
  Result := False;
  FLastError := '';
  
  if FProtocol = ppNative then
  begin
    // Native: page printed through the installed OS printer (LCL Printer),
    // no serial port or socket. PrinterName = '' keeps the default printer.
    if FPrinterName <> '' then
    begin
      try
        Res := Printer.Printers.IndexOf(FPrinterName);
        if Res < 0 then
        begin
          FLastError := 'Printer not installed: ' + FPrinterName;
          Exit;
        end;
        Printer.PrinterIndex := Res;
      except
        on E: Exception do
        begin
          FLastError := 'Native Printer Error: ' + E.Message;
          Exit;
        end;
      end;
    end;
    FPageLines.Clear;
    FActive := True;
    Result := True;
    Exit;
  end;

  if FInterfaceType = piUsb then
  begin
    if OpenUsb then
    begin
      FActive := True;
      Result := True;
      if Assigned(FDriver) then
        SendRawString(FDriver.InitPrint);
    end;
  end
  else if FInterfaceType = piSerial then
  begin
    FSerialHandle := SerOpen(FDeviceName);
    if FSerialHandle <> 0 then
    begin
      SerSetParams(FSerialHandle, FSerialBaud, 8, NoneParity, 1, []);
      FActive := True;
      Result := True;
      if Assigned(FDriver) then
        SendRawString(FDriver.InitPrint);
    end
    else
      FLastError := 'Failed to open serial POS printer on ' + FDeviceName;
  end
  else
  begin
    FSocket := fpSocket(AF_INET, SOCK_STREAM, 0);
    if FSocket = TSocket(-1) then
    begin
      FLastError := 'Could not create socket.';
      Exit;
    end;
    
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(FPort);
    
    if not ResolveHost(FHost, Addr.sin_addr) then
    begin
      sockets.CloseSocket(FSocket);
      FSocket := TSocket(-1);
      FLastError := 'Host resolution failed: ' + FHost;
      Exit;
    end;
    
    Res := fpConnect(FSocket, @Addr, SizeOf(Addr));
    if Res < 0 then
    begin
      sockets.CloseSocket(FSocket);
      FSocket := TSocket(-1);
      FLastError := 'Connection to host failed.';
      Exit;
    end;
    
    FActive := True;
    Result := True;
    if Assigned(FDriver) then
      SendRawString(FDriver.InitPrint);
  end;
end;

procedure TAIPOSPrinter.CloseConnection;
begin
  if not FActive then Exit;
  
  if FProtocol = ppNative then
  begin
    FActive := False;
    Exit;
  end;
  
  if FInterfaceType = piUsb then
    CloseUsb
  else if FInterfaceType = piSerial then
  begin
    if FSerialHandle <> 0 then
    begin
      SerClose(FSerialHandle);
      FSerialHandle := 0;
    end;
  end
  else
  begin
    if FSocket <> TSocket(-1) then
    begin
      sockets.CloseSocket(FSocket);
      FSocket := TSocket(-1);
    end;
  end;
  
  FActive := False;
end;

function TAIPOSPrinter.SendRawBytes(const ABytes: array of Byte): Boolean;
var
  Res: Integer;
begin
  Result := False;
  if not FActive then Exit;
  if Length(ABytes) = 0 then Exit(True);
  
  if FInterfaceType = piUsb then
    Result := WriteUsb(ABytes)
  else if FInterfaceType = piSerial then
  begin
    if FSerialHandle <> 0 then
      Result := SerWrite(FSerialHandle, ABytes[0], Length(ABytes)) = Length(ABytes);
  end
  else
  begin
    if FSocket <> TSocket(-1) then
    begin
      try
        Res := fpsend(FSocket, @ABytes[0], Length(ABytes), 0);
        Result := Res = Length(ABytes);
        if not Result then
          FLastError := 'Socket Write Error: did not write all bytes.';
      except
        on E: Exception do
          FLastError := 'Socket Write Error: ' + E.Message;
      end;
    end;
  end;
end;

function TAIPOSPrinter.SendRawString(const AStr: string): Boolean;
var
  Buffer: array of Byte;
  I: Integer;
begin
  Result := False;
  if Length(AStr) = 0 then Exit(True);
  SetLength(Buffer, Length(AStr));
  for I := 1 to Length(AStr) do
    Buffer[I - 1] := Byte(AStr[I]);
  Result := SendRawBytes(Buffer);
end;

function TAIPOSPrinter.PrintText(const AText: string): Boolean;
begin
  if FProtocol = ppNative then
  begin
    FPageLines.Add(AText);
    Result := True;
  end
  else
    Result := SendRawString(AText);
end;

function TAIPOSPrinter.PrintTextLine(const AText: string): Boolean;
begin
  if FProtocol = ppNative then
  begin
    FPageLines.Add(AText);
    Result := True;
  end
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.LineText(AText))
  else
    Result := SendRawString(AText + #10);
end;

procedure TAIPOSPrinter.ClearPage;
begin
  FPageLines.Clear;
end;

function TAIPOSPrinter.SetBold(const ABold: Boolean): Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
  begin
    if ABold then
      Result := SendRawString(FDriver.Negrito)
    else
      Result := SendRawString(FDriver.Normal);
  end
  else
    Result := False;
end;

// Alias to match old API if needed
function TAIPOSPrinter.SetNormal: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Normal)
  else
    Result := False;
end;

function TAIPOSPrinter.SetDoubleText: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.DoubleTexto)
  else
    Result := False;
end;

function TAIPOSPrinter.SetUnderline(const AUnderline: Boolean): Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
  begin
    if AUnderline then
      Result := SendRawString(FDriver.Sublinhado)
    else
      Result := SendRawString(FDriver.Normal);
  end
  else
    Result := False;
end;

function TAIPOSPrinter.AlignCenter: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Centralizado)
  else
    Result := False;
end;

// AlignLeft / AlignRight support
function TAIPOSPrinter.AlignLeft: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.AlinhadoEsquerda)
  else
    Result := False;
end;

function TAIPOSPrinter.AlignRight: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.AlinhadoDireita)
  else
    Result := False;
end;

function TAIPOSPrinter.CutPaper: Boolean;
var
  I, Y: Integer;
begin
  if FProtocol = ppNative then
  begin
    Result := True;
    try
      if FPageLines.Count > 0 then
      begin
        Printer.BeginDoc;
        Printer.Canvas.Font.Name := 'Courier New';
        Printer.Canvas.Font.Size := 10;
        Y := 20;
        for I := 0 to FPageLines.Count - 1 do
        begin
          Printer.Canvas.TextOut(20, Y, FPageLines[I]);
          Y := Y + Printer.Canvas.TextHeight(FPageLines[I]) + 5;
        end;
        Printer.EndDoc;
        FPageLines.Clear;
      end;
    except
      on E: Exception do
      begin
        Result := False;
        FLastError := 'Native Print Error: ' + E.Message;
      end;
    end;
  end
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Guilhotina)
  else
    Result := False;
end;

// OpenDrawer support
function TAIPOSPrinter.OpenDrawer: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.AcionaGaveta)
  else
    Result := False;
end;

// PrintBarcode / PrintQRCode / Beep
function TAIPOSPrinter.PrintBarcode(const ACode: string; H: Byte = 80; R: Byte = 3; I: Byte = 2): Boolean;
begin
  if FProtocol = ppNative then
  begin
    FPageLines.Add('[Barcode: ' + ACode + ']');
    Result := True;
  end
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Barra1D(ACode, H, R, I))
  else
    Result := False;
end;

function TAIPOSPrinter.PrintQRCode(const ACode: string): Boolean;
begin
  if FProtocol = ppNative then
  begin
    FPageLines.Add('[QR Code: ' + ACode + ']');
    Result := True;
  end
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Barra2D(ACode))
  else
    Result := False;
end;

function TAIPOSPrinter.Beep: Boolean;
begin
  if FProtocol = ppNative then
    Result := True
  else if Assigned(FDriver) then
    Result := SendRawString(FDriver.Beep)
  else
    Result := False;
end;

initialization
  {$I aiposprinter_icon.lrs}

end.
