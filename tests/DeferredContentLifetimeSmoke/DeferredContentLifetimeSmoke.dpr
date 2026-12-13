program DeferredContentLifetimeSmoke;

uses System.SysUtils, System.Classes, System.IOUtils, FMX.Forms, FMX.Types,
  nbDocking.Types, nbDocking.PaneHost;

type
  TCountedPane = class(TnbDockingPaneContent)
  public
    Slot: Integer;
    destructor Destroy; override;
    procedure AskClose;
  end;
  TProbe = class(TForm)
  private
    Timer: TTimer;
    PendingOwner: TComponent;
    procedure Tick(Sender: TObject);
    procedure FreePendingOwner;
    procedure Scenario(Route, Lifetime: Integer);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Error(Sender: TObject; E: Exception);
  end;

var LogFile: TextFile; Checks: Integer; Counts: array[0..31] of Integer;

procedure Log(const S: string);
begin WriteLn(LogFile,S); Flush(LogFile); end;

procedure Check(Value: Boolean; const S: string);
begin
  if not Value then raise Exception.Create('FAIL '+S);
  Inc(Checks); Log('PASS '+S);
end;

destructor TCountedPane.Destroy;
begin Inc(Counts[Slot]); inherited; end;

procedure TCountedPane.AskClose;
begin RequestClose; end;

constructor TProbe.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Width:=700; Height:=500; Caption:='Deferred content lifetime synthetic fixture';
  Timer:=TTimer.Create(Self); Timer.Enabled:=False;
  Timer.Interval:=30; Timer.OnTimer:=Tick; Timer.Enabled:=True;
end;

procedure TProbe.FreePendingOwner;
begin FreeAndNil(PendingOwner); end;

procedure TProbe.Scenario(Route, Lifetime: Integer);
var Owner: TComponent; Host: TnbDockingPaneHost; Pane, Peer: TCountedPane;
  Slot, PeerSlot: Integer;
begin
  Slot:=Route*5+Lifetime; PeerSlot:=24;
  Log(Format('CASE route=%d lifetime=%d',[Route,Lifetime]));
  Owner:=TComponent.Create(nil); Host:=TnbDockingPaneHost.Create(Self);
  Host.Parent:=Self; Host.Align:=TAlignLayout.Client;
  Pane:=TCountedPane.Create(Owner); Pane.Slot:=Slot; Pane.Caption:='Synthetic';
  Host.AddTabWithContent(Pane.Caption,Pane);
  Peer:=nil;
  if Route=3 then
  begin
    Peer:=TCountedPane.Create(Owner); Peer.Slot:=PeerSlot;
    Host.SplitActive(sdRight,Peer); Host.ActivateContent(Pane);
  end;
  CheckSynchronize;
  try
    if Lifetime=3 then
    begin
      PendingOwner:=Owner;
      TThread.ForceQueue(nil,FreePendingOwner);
    end;
    case Route of
      0: Host.CloseTab(0);
      1,3: Host.CloseActive;
      2: Pane.AskClose;
    end;
    Check(Counts[Slot]=0,'close defers destruction until after caller returns');
    Check(Pane.Parent=nil,'closed content detaches immediately');
    if Route=3 then Check(Host.ActiveLeafContent=Peer,'split peer remains active');
    case Lifetime of
      0: begin FreeAndNil(Owner); Check(Counts[Slot]=1,'owner destroys pending content once'); end;
      1: begin FreeAndNil(Host); Check(Counts[Slot]=0,'host destruction preserves external pending ownership'); end;
      2: begin Pane.Free; Check(Counts[Slot]=1,'explicit destruction removes pending content safely'); end;
    end;
    CheckSynchronize;
    if Lifetime=3 then
    begin
      Owner:=nil;
      Check(PendingOwner=nil,'earlier same-batch action destroys owner');
    end;
    Check(Counts[Slot]=1,'queue drain leaves exactly one content destruction');
  finally
    Host.Free; Owner.Free;
    if Lifetime=3 then PendingOwner:=nil;
    CheckSynchronize;
  end;
  Check(Counts[Slot]=1,'final teardown does not destroy closed content twice');
end;

procedure TProbe.Tick(Sender: TObject);
begin
  Timer.Enabled:=False;
  try
    for var Route:=0 to 3 do
      for var Lifetime:=0 to 3 do Scenario(Route,Lifetime);
    Log('DEFERRED CONTENT LIFETIME PASS '+Checks.ToString);
    Application.Terminate;
  except on E: Exception do Error(Self,E); end;
end;

procedure TProbe.Error(Sender: TObject; E: Exception);
begin Log(E.ClassName+': '+E.Message); Halt(1); end;

{$IFDEF MACOS}
function Running: TApplicationState;
begin Result:=TApplicationState.Running; end;
{$ENDIF}

var Probe: TProbe; OutputRoot, Profile: string;
begin
  if ParamCount<>1 then Halt(2);
  OutputRoot:=TPath.GetFullPath(ParamStr(1));
  {$IFDEF MSWINDOWS}Profile:=GetEnvironmentVariable('LOCALAPPDATA');
  {$ELSE}Profile:=GetEnvironmentVariable('XDG_DATA_HOME');{$ENDIF}
  if not SameText(ExcludeTrailingPathDelimiter(Profile),TPath.Combine(OutputRoot,'profile')) then Halt(2);
  if TFile.Exists(TPath.Combine(OutputRoot,'result.log')) then Halt(2);
  ForceDirectories(OutputRoot);
  AssignFile(LogFile,TPath.Combine(OutputRoot,'result.log')); Rewrite(LogFile);
  try
    Application.Initialize;
    {$IFDEF MACOS}Application.ApplicationStateQuery:=Running;{$ENDIF}
    Probe:=TProbe.Create(nil); Application.MainForm:=Probe;
    Application.OnException:=Probe.Error; Probe.Show; Application.Run;
    Probe.Free; CheckSynchronize;
    Log('DEFERRED CONTENT LIFETIME EXIT PASS');
  finally CloseFile(LogFile); end;
end.
