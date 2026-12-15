program TabGroupLifetimeSmoke;

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects,
  nbDocking.Types, nbDocking.PaneHost;

type
  TControlAccess = class(TControl);
  TProbe = class(TForm)
  private
    Host: TnbDockingPaneHost;
    Timer: TTimer;
    Watched: TComponent;
    Destroyed: Boolean;
    Phase: Integer;
    procedure CheckFocusClicks;
    procedure Tick(Sender: TObject);
    procedure Check(Condition: Boolean; const Message: string);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

var
  Output: TextFile;
  Failed: Boolean;

constructor TProbe.Create(AOwner: TComponent);
var
  I: Integer;
  Content: TnbDockingPaneContent;
begin
  inherited CreateNew(AOwner);
  SetBounds(100, 100, 900, 600);
  Host := TnbDockingPaneHost.Create(Self);
  Host.Parent := Self;
  Host.VisibleTabs := True;
  Content := TnbDockingPaneContent.Create(Host);
  Host.SetInitialContent(Content);
  Host.SplitActive(sdRight, TnbDockingPaneContent.Create(Host));
  for I := 1 to 2 do
  begin
    Content := TnbDockingPaneContent.Create(Host);
    Content.Caption := 'Duplicate ' + I.ToString;
    Host.AddTabWithContent(Content.Caption, Content);
  end;
  Host.ActivateTab(0);
  Timer := TTimer.Create(Self);
  Timer.Enabled := False;
  Timer.Interval := 700;
  Timer.OnTimer := Tick;
end;

procedure TProbe.Check(Condition: Boolean; const Message: string);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure TProbe.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (Operation = opRemove) and (AComponent = Watched) then
  begin
    Destroyed := True;
    Watched := nil;
  end;
  inherited;
end;

procedure TProbe.CheckFocusClicks;
var
  I, J: Integer;
  Item: TPaneFocusItem;
  Target, Previous: TnbDockingPaneContent;
begin
  Host.FocusMode := True;
  for I := 1 to 12 do
  begin
    Previous := Host.ActiveLeafContent;
    Item := nil;
    for J := 0 to Host.ComponentCount - 1 do
      if Host.Components[J] is TPaneFocusItem then
      begin
        Item := TPaneFocusItem(Host.Components[J]);
        if Item.Leaf.Content <> Previous then Break;
      end;
    Check(Item <> nil, 'Missing focus item');
    Target := Item.Leaf.Content;
    Check(Target <> Previous, 'Missing focus peer');
    Watched := Item;
    Destroyed := False;
    Item.FreeNotification(Self);
    Item.OnMouseDown(Item, TMouseButton.mbLeft, [ssLeft], 8, 8);
    Check(not Destroyed, 'Focus item freed inside MouseDown');
    Check((Target.Parent <> nil) and (Previous.Parent = nil) and
      (Target = Host.ActiveLeafContent), 'Incorrect visible focus content');
    Target.Caption := 'Focused ' + I.ToString;
    Check(not Destroyed, 'Caption update destroyed focus item');
    TControlAccess(Item).MouseUp(TMouseButton.mbLeft, [], 8, 8);
    TControlAccess(Item).MouseDown(TMouseButton.mbLeft, [ssLeft], 8, 8);
    Check(not Destroyed, 'Repeated click destroyed focus item');
    TControlAccess(Item).MouseUp(TMouseButton.mbLeft, [], 8, 8);
  end;
  Host.FocusMode := False;
  Check(Destroyed and (Host.Tree.LeafCount = 4), 'Focus exit changed group');
  Writeln(Output, 'FOCUS SIDEBAR PASS');
end;

procedure TProbe.Tick(Sender: TObject);
var
  Child: TFmxObject;
  Button: TRectangle;
  Start, Finish: TPointF;
begin
  Timer.Enabled := False;
  try
    if Phase < 2 then
    begin
      if Phase > 0 then Check(Destroyed, 'Retired button was not released');
      Button := nil;
      for Child in Host.TabBarControl.Children do
        if (Child is TRectangle) and (Child.Tag = 1) and
          Assigned(TRectangle(Child).OnMouseDown) then
          Button := TRectangle(Child);
      Check(Button <> nil, 'Missing source tab');
      Watched := Button;
      Destroyed := False;
      Button.FreeNotification(Self);
      Start := PointF(Button.Width / 2, Button.Height / 2);
      Finish := Button.ScreenToLocal(Host.LocalToScreen(PointF(8, Host.Height / 2)));
      Button.OnMouseDown(Button, TMouseButton.mbLeft, [], Start.X, Start.Y);
      Button.OnMouseMove(Button, [ssLeft], Finish.X, Finish.Y);
      if FindCmdLineSwitch('event-only') then
        Button.OnMouseUp(Button, TMouseButton.mbLeft, [], Finish.X, Finish.Y)
      else
        TControlAccess(Button).MouseUp(TMouseButton.mbLeft, [], Finish.X, Finish.Y);
      Check(not Destroyed, 'Tab button freed inside its MouseUp event');
      Check(Button.Parent = nil, 'Retired button still attached');
      Check(Host.TabCount = 2 - Phase, 'Source tab not removed');
      Check(Host.Tree.LeafCount = 3 + Phase, 'Group did not gain source pane');
      Inc(Phase);
      Timer.Enabled := True;
      Exit;
    end;
    Check(Destroyed, 'Final retired button was not released');
    CheckFocusClicks;
    // Destruction before the deferred release runs must also be safe.
    Host.RefreshTabLayout;
    FreeAndNil(Host);
    Writeln(Output, 'TAB GROUP LIFETIME PASS');
    Flush(Output);
  except
    on E: Exception do
    begin
      Failed := True;
      Writeln(Output, E.ClassName + ': ' + E.Message);
      Flush(Output);
    end;
  end;
  Application.Terminate;
  // Cocoa queues NSApplication.stop; drain it before all fixture timers stop.
  CheckSynchronize;
end;

{$IFDEF MACOS}
function ProbeState: TApplicationState;
begin
  Result := TApplicationState.Running;
end;
{$ENDIF}

var
  Form: TProbe;
begin
  AssignFile(Output, ParamStr(1));
  Rewrite(Output);
  try
    Application.Initialize;
{$IFDEF MACOS}
    Application.ApplicationStateQuery := ProbeState;
{$ENDIF}
    Form := TProbe.Create(nil);
    try
      Application.MainForm := Form;
      Form.Show;
      Form.Timer.Enabled := True;
      Application.Run;
      Writeln(Output, 'TAB GROUP LIFETIME EXIT PASS');
    finally
      Form.Free;
    end;
  finally
    CloseFile(Output);
  end;
  if Failed then ExitCode := 1;
end.
