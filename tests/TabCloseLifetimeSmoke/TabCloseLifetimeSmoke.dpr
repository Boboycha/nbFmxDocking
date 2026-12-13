program TabCloseLifetimeSmoke;

uses System.SysUtils, System.Classes, System.IOUtils, System.Types, System.UITypes,
  FMX.Forms, FMX.Types, FMX.Controls, FMX.Objects,
  nbDocking.Types, nbDocking.PaneTree, nbDocking.PaneHost;

type
  TControlAccess = class(TControl);
  TCountedPane = class(TnbDockingPaneContent)
  public
    Slot: Integer;
    Allowed: Boolean;
    OnQuery: TNotifyEvent;
    function CanClose: Boolean; override;
    destructor Destroy; override;
  end;
  TProbe = class(TForm)
  private
    Timer: TTimer;
    PendingOwner: TComponent;
    CloseEvents: Integer;
    ActionHost: TnbDockingPaneHost;
    ActionPane: TCountedPane;
    ActionKind: Integer;
    procedure MutateOnQuery(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure FreePendingOwner;
    procedure Closed(Sender: TObject; Index: Integer);
    procedure Scenario(Kind: Integer);
    procedure Transfer(Kind: Integer);
    procedure FailOnce(Sender: TObject; OldIndex, NewIndex: Integer);
    procedure FailSplit(Sender: TPaneTree);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Error(Sender: TObject; E: Exception);
  end;

var LogFile: TextFile; Counts: array[0..95] of Integer;
  Checks: Integer; BaselineStale, BaselineVeto, BaselineButton, Baseline: Boolean;

procedure Log(const S: string);
begin WriteLn(LogFile,S); Flush(LogFile); end;

procedure Check(Value: Boolean; const S: string);
begin
  if not Value then raise Exception.Create('FAIL '+S);
  Inc(Checks); Log('PASS '+S);
end;

function TCountedPane.CanClose: Boolean;
var Handler: TNotifyEvent;
begin
  Result:=Allowed; Handler:=OnQuery;
  if Assigned(Handler) then Handler(Self);
end;

destructor TCountedPane.Destroy;
begin Inc(Counts[Slot]); inherited; end;

function AddPane(Owner: TComponent; Host: TnbDockingPaneHost; Slot: Integer): TCountedPane;
begin
  Result:=TCountedPane.Create(Owner); Result.Slot:=Slot; Result.Allowed:=True;
  Result.Caption:='Synthetic '+Slot.ToString;
  Host.AddTabWithContent(Result.Caption,Result);
end;

function CloseButton(Host: TnbDockingPaneHost; Index: Integer): TControl;
begin
  for var I:=0 to Host.TabBarControl.ChildrenCount-1 do
    if Host.TabBarControl.Children[I] is TRectangle then
    begin
      var Tab:=TControl(Host.TabBarControl.Children[I]);
      if (Tab=Host.AddButtonControl) or (Tab.Tag<>Index) then Continue;
      for var J:=0 to Tab.ChildrenCount-1 do
        if (Tab.Children[J] is TRectangle) and
          Assigned(TControlAccess(Tab.Children[J]).OnMouseDown) then
          Exit(TControl(Tab.Children[J]));
    end;
  raise Exception.Create('Close button missing');
end;

procedure ClickClose(Control: TControl);
begin
  TControlAccess(Control).MouseDown(TMouseButton.mbLeft,[],2,2);
  // Both calls execute the framework code following the production callback.
  TControlAccess(Control).MouseUp(TMouseButton.mbLeft,[],2,2);
end;

constructor TProbe.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption:='Tab close lifetime synthetic fixture'; Width:=700; Height:=500;
  Timer:=TTimer.Create(Self); Timer.Enabled:=False;
  Timer.Interval:=30; Timer.OnTimer:=Tick; Timer.Enabled:=True;
end;

procedure TProbe.FreePendingOwner;
begin FreeAndNil(PendingOwner); end;

procedure TProbe.Closed(Sender: TObject; Index: Integer);
begin
  Inc(CloseEvents);
  if CloseEvents <> 1 then Exit;
  case ActionKind of
    17: ActionHost.CloseTab(0);
    18: ActionHost.CloseTab(Index);
    19,20: FreeAndNil(ActionHost);
    21: ActionHost.ActivateTab(0);
    22: raise EAbort.Create('synthetic listener error');
  end;
end;

procedure TProbe.MutateOnQuery(Sender: TObject);
begin
  TCountedPane(Sender).OnQuery:=nil;
  case ActionKind of
    23: ActionHost.ActivateTab(0);
    14: ActionHost.CloseTab(0);
    15: FreeAndNil(ActionHost);
    16: begin
      ActionHost.ActivateContent(ActionPane);
      var Removed:=ActionHost.TakeActiveContent;
      Check(Removed=ActionPane,'permission query removes intended sibling');
      Removed.Free; ActionPane:=nil;
    end;
  end;
end;

procedure TProbe.Scenario(Kind: Integer);
var Owner: TComponent; Host, Other: TnbDockingPaneHost;
  Target, Peer, Extra: TCountedPane; Button: TControl; Slot: Integer;
  Raised: Boolean;
begin
  Log('CASE '+Kind.ToString);
  CloseEvents:=0; ActionKind:=0; Slot:=Kind*4;
  Owner:=TComponent.Create(nil);
  Host:=TnbDockingPaneHost.Create(Owner); Host.Parent:=Self;
  Host.Align:=TAlignLayout.Client; Host.VisibleTabs:=True; Host.OnTabClosed:=Closed;
  Other:=nil; Extra:=nil;
  Peer:=AddPane(Owner,Host,Slot);
  Target:=AddPane(Owner,Host,Slot+1);
  if Kind in [11,16] then
  begin
    Extra:=TCountedPane.Create(Owner); Extra.Slot:=Slot+2; Extra.Allowed:=Kind=16;
    Host.SplitActive(sdRight,Extra);
  end;
  CheckSynchronize;
  try
    if Kind >= 17 then
    begin
      ActionKind:=Kind; ActionHost:=Host;
      if Kind=17 then Extra:=AddPane(Owner,Host,Slot+2);
      if Kind=23 then Target.OnQuery:=MutateOnQuery;
      if Kind=22 then
      begin
        Raised:=False;
        try Host.CloseTab(1); except on E:EAbort do Raised:=True; end;
        Check(Raised and (Host.TabCount=2),'exception preserves both tabs');
      end;
      if Kind in [18,20,21,23] then Host.CloseActive else Host.CloseTab(1);
      CheckSynchronize; CheckSynchronize;
      case Kind of
        17: Check((Host.TabCount=1) and (Host.ActiveLeafContent=Extra) and
          (Counts[Slot+1]=1),'listener removes earlier tab without closing replacement');
        18: Check((CloseEvents=1) and (Host.TabCount=1) and
          (Host.ActiveLeafContent=Peer),'recursive close is ignored');
        19,20: Check(ActionHost=nil,'listener may destroy host during close');
        21,23: Check((Host.TabCount=2) and (Host.ActiveLeafContent=Peer) and
          (Counts[Slot+1]=0),'selection change cancels stale leaf closure');
        22: Check((Host.TabCount=1) and (CloseEvents=2),'retry after exception succeeds');
      end;
      Exit;
    end;
    Button:=CloseButton(Host,1);
    if Kind=13 then
    begin
      Host.CloseTab(1); Extra:=AddPane(Owner,Host,Slot+2);
      ClickClose(Button);
      CheckSynchronize; CheckSynchronize;
      if BaselineButton then Check(Host.TabCount=1,'BASELINE detached close button closes replacement')
      else begin
        Check(Host.TabCount=2,'detached close button cannot close replacement tab');
        Check(Host.ActiveLeafContent=Extra,'replacement survives stale button event');
      end;
      Exit;
    end;
    if Kind=8 then
    begin
      Button.Tag:=-1; Raised:=False;
      try ClickClose(Button); except on E:Exception do
        begin Raised:=True; Log('STALE INDEX '+E.ClassName+': '+E.Message); end;
      end;
      if BaselineStale then Check(Raised,'BASELINE stale index raises before queue')
      else Check(not Raised,'stale close index is ignored');
      CheckSynchronize; Check(Host.TabCount=2,'stale index preserves both tabs');
      Exit;
    end;
    if Kind=1 then Target.Allowed:=False;
    if Kind=4 then
    begin
      PendingOwner:=Owner;
      TThread.ForceQueue(nil,FreePendingOwner);
    end;
    ClickClose(Button);
    Check(Host.TabCount=2,'close request remains deferred after complete mouse dispatch');
    Check(Counts[Slot+1]=0,'content survives close button event');
    case Kind of
      0: ;
      1: ;
      2: Target.Allowed:=False;
      3: begin FreeAndNil(Owner); Host:=nil; end;
      4: ;
      5: begin Host.CloseTab(1); Extra:=AddPane(Owner,Host,Slot+2); end;
      6: begin Host.CloseTab(0); AddPane(Owner,Host,Slot+2); end;
      7: ClickClose(Button);
      9: begin FreeAndNil(Host); end;
      14,15,16: begin
        ActionHost:=Host; ActionKind:=Kind;
        if Kind=14 then AddPane(Owner,Host,Slot+2);
        if Kind=16 then ActionPane:=Extra;
        Target.OnQuery:=MutateOnQuery;
      end;
      12: begin
        Extra:=TCountedPane.Create(Owner); Extra.Slot:=Slot+2; Extra.Allowed:=False;
        Host.SplitActive(sdRight,Extra);
      end;
      10: begin
        Other:=TnbDockingPaneHost.Create(Self); Other.Parent:=Self;
        AddPane(Other,Other,Slot+2); FreeAndNil(Other);
      end;
    end;
    CheckSynchronize; CheckSynchronize;
    if Kind=15 then Host:=nil;
    if Kind=4 then
    begin
      Owner:=nil; Host:=nil;
      Check(PendingOwner=nil,'earlier same-batch callback destroys owner');
    end;
    case Kind of
      11,12: begin
        Check(Host.TabCount=2,'current split-group veto preserves whole tab');
        Check(CloseEvents=0,'group veto emits no close event');
        Check(Host.TabTree(1).LeafCount=2,'both split-group leaves survive veto');
      end;
      1: begin
        Check(Host.TabCount=2,'initial close veto preserves tab');
        Check(CloseEvents=0,'veto produces no close event');
      end;
      2: begin
        if BaselineVeto then Check(Host.TabCount=1,'BASELINE queued close ignores new veto')
        else begin
          Check(Host.TabCount=2,'delivery rechecks a newly introduced veto');
          Check(CloseEvents=0,'late veto produces no close event');
          Target.Allowed:=True; ClickClose(CloseButton(Host,1));
          CheckSynchronize; CheckSynchronize;
          Check(Host.TabCount=1,'new request closes after veto clears');
        end;
      end;
      3,4,9,15: Check(Counts[Slot+1]=1,'owner or host teardown cancels request without double destruction');
      14: begin
        Check(Host.TabCount=1,'permission side effect does not close replacement index');
        Check(Counts[Slot+1]=1,'permission side effect still closes intended tab');
      end;
      16: begin
        Check(Host.TabCount=1,'changing split group during permission check remains safe');
        Check(Counts[Slot+1]=1,'intended terminal closes after sibling restoration');
      end;
      5: begin
        Check(Host.TabCount=2,'deleted identity does not close replacement tab');
        Check(Host.ActiveLeafContent=Extra,'replacement tab remains active');
      end;
      6: begin
        Check(Host.TabCount=1,'request resolves intended tab after its index shifts');
        Check(Counts[Slot+1]=1,'intended shifted tab content destroyed once');
      end;
    else
      Check(Host.TabCount=1,'deferred request closes intended tab');
      Check(CloseEvents=1,'normal or duplicate request emits one close event');
      Check(Counts[Slot+1]=1,'closed tab content destroyed once');
      Check(Host.ActiveLeafContent=Peer,'unrequested peer survives');
    end;
  finally
    Other.Free;
    if Kind<>4 then Owner.Free;
    PendingOwner:=nil;
    CheckSynchronize; CheckSynchronize;
  end;
  Check(Counts[Slot+1]=1,'final teardown preserves exactly one target destruction');
end;

procedure TProbe.FailOnce(Sender: TObject; OldIndex, NewIndex: Integer);
begin
  TnbDockingPaneHost(Sender).OnActiveTabChanged := nil;
  raise EAbort.Create('synthetic activation failure');
end;

procedure TProbe.FailSplit(Sender: TPaneTree);
begin
  raise EAbort.Create('synthetic split notification failure');
end;

procedure TProbe.Transfer(Kind: Integer);
var
  Owner: TComponent;
  Source, Dest: TnbDockingPaneHost;
  Moving, Peer: TCountedPane;
  Raised, Moved: Boolean;
  P: TPointF;
begin
  Log('TRANSFER '+Kind.ToString);
  Owner := TComponent.Create(nil);
  try
    Source := TnbDockingPaneHost.Create(Owner);
    Source.Parent := Self;
    Dest := TnbDockingPaneHost.Create(Owner);
    Dest.Parent := Self;
    Dest.Align := TAlignLayout.Client;
    AddPane(Owner,Source,0);
    Moving := AddPane(Owner,Source,1);
    Peer := AddPane(Owner,Dest,2);
    P := Dest.LocalToScreen(PointF(8,Dest.Height/2));
    case Kind of
      1: Dest.OnActiveTabChanged := FailOnce;
      2: Source.OnActiveTabChanged := FailOnce;
      3: P := Dest.LocalToScreen(PointF(-100,-100));
      4: Dest.Tree.OnChanged := FailSplit;
    end;
    Raised := False;
    Moved := False;
    try
      Moved := Source.MoveTabTo(1,Dest,P,Kind < 3);
    except
      on E:EAbort do Raised := True;
    end;
    Check(Raised=(Kind in [1,2,4]),'only injected exceptions propagate');
    Check(Moved=(Kind=0),'only completed transfer returns true');
    if Kind in [2,3] then
    begin
      Check((Source.TabCount=2) and (Source.TabActiveContent(1)=Moving),
        'unclaimed terminal restored once');
      Check((Dest.TabCount=1) and (Dest.ActiveLeafContent=Peer),'rejection preserves destination');
    end
    else
    begin
      Check(Source.TabCount=1,'adopted root never returned to source');
      if Kind=4 then
      begin
        Dest.Tree.OnChanged := nil;
        Check((Dest.Tree.LeafCount=2) and (Dest.Tree.FirstLeaf.Content=Moving),
          'split owns moved content after notification failure');
      end
      else
        Check((Dest.TabCount=2) and (Dest.TabActiveContent(1)=Moving),
          'destination owns moved content after activation');
    end;
  finally
    Owner.Free;
    CheckSynchronize;
  end;
end;

procedure TProbe.Tick(Sender: TObject);
begin
  Timer.Enabled:=False;
  try
    if BaselineStale then Scenario(8)
    else if BaselineVeto then Scenario(2)
    else if BaselineButton then Scenario(13)
    else
    begin
      for var I:=0 to 23 do Scenario(I);
      for var I:=0 to 4 do Transfer(I);
    end;
    if Baseline then Log('TAB CLOSE BASELINE PASS '+Checks.ToString)
    else Log('TAB CLOSE LIFETIME PASS '+Checks.ToString);
    Application.Terminate;
    CheckSynchronize;
  except on E: Exception do Error(Self,E); end;
end;

procedure TProbe.Error(Sender: TObject; E: Exception);
begin Log(E.ClassName+': '+E.Message); Halt(1); end;

{$IFDEF MACOS}
function Running: TApplicationState;
begin Result:=TApplicationState.Running; end;
{$ENDIF}

var Probe: TProbe; Root, Profile: string;
begin
  if (ParamCount<1) or (ParamCount>2) then Halt(2);
  BaselineStale:=ParamStr(2)='--expect-stale-index';
  BaselineVeto:=ParamStr(2)='--expect-late-veto';
  BaselineButton:=ParamStr(2)='--expect-stale-button';
  Baseline:=BaselineStale or BaselineVeto or BaselineButton;
  if (ParamCount=2) and not Baseline then Halt(2);
  Root:=System.IOUtils.TPath.GetFullPath(ParamStr(1));
  {$IFDEF MSWINDOWS}Profile:=GetEnvironmentVariable('LOCALAPPDATA');
  {$ELSE}Profile:=GetEnvironmentVariable('XDG_DATA_HOME');{$ENDIF}
  if not SameText(ExcludeTrailingPathDelimiter(Profile),System.IOUtils.TPath.Combine(Root,'profile')) then Halt(2);
  if TFile.Exists(System.IOUtils.TPath.Combine(Root,'result.log')) then Halt(2);
  ForceDirectories(Root);
  AssignFile(LogFile,System.IOUtils.TPath.Combine(Root,'result.log')); Rewrite(LogFile);
  try
    Application.Initialize;
    {$IFDEF MACOS}Application.ApplicationStateQuery:=Running;{$ENDIF}
    Probe:=TProbe.Create(nil); Application.MainForm:=Probe;
    Application.OnException:=Probe.Error; Probe.Show; Application.Run;
    Probe.Free; CheckSynchronize;
    if Baseline then Log('TAB CLOSE BASELINE EXIT PASS')
    else Log('TAB CLOSE LIFETIME EXIT PASS');
  finally CloseFile(LogFile); end;
end.
