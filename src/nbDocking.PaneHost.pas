unit nbDocking.PaneHost;

(*
  TnbDockingPaneHost keeps the docking tree and visual split layout.
  Design-time panes are real TnbDockingPaneContent children. User controls live
  inside those content controls and are streamed by normal FMX parent/child rules.
  Runtime rebuild detaches live content controls before recreating transient slots,
  so slots can be freed without freeing their content.
*)

interface

uses
  System.Classes, System.SysUtils, System.UITypes, System.Types,
  System.Generics.Collections, System.Messaging,
  System.Math,
  FMX.Types, FMX.Controls, FMX.Layouts, FMX.StdCtrls, FMX.Objects,
  FMX.Dialogs, FMX.DialogService.Sync,
  FMX.Graphics,
  nbDocking.Types, nbDocking.PaneTree, nbDocking.DropOverlay;

const
  PANE_TAB_BAR_HEIGHT = 44;
  PANE_TAB_ADD_BUTTON_WIDTH = 34;
  PANE_TAB_DRAG_THRESHOLD = 5;
  PANE_ROOT_DROP_EDGE_SIZE = 32;
  PANE_TAB_MARGIN = 2;
  PANE_TAB_SPACING = 2;
  PANE_TAB_CROSS_MARGIN = 4;
  PANE_TAB_CLOSE_SIZE = 16;
  PANE_TAB_MIN_WIDTH = 104;
  PANE_TAB_TEXT_PADDING = 28;
  {$IFDEF LINUX}
  PANE_TAB_ICON_FONT = '';
  PANE_TAB_ICON_ADD = '+';
  PANE_TAB_ICON_CLOSE = 'x';
  {$ELSEIF Defined(MACOS)}
  PANE_TAB_ICON_FONT = '';
  PANE_TAB_ICON_ADD = '+';
  PANE_TAB_ICON_CLOSE = #$00D7;
  {$ELSE}
  PANE_TAB_ICON_FONT = 'Segoe MDL2 Assets';
  PANE_TAB_ICON_ADD = #$E710;
  PANE_TAB_ICON_CLOSE = #$E711;
  {$ENDIF}

type
  TContentFactoryEvent = procedure(Sender: TObject;
    var AContent: TnbDockingPaneContent) of object;
  TActiveLeafChangeEvent = procedure(Sender: TObject;
    AOldLeaf, ANewLeaf: TPaneLeaf) of object;
  TContentHeaderChangeEvent = procedure(Sender: TObject;
    AContent: TnbDockingPaneContent) of object;
  TPaneHostTabChangeEvent = procedure(Sender: TObject;
    AOldIndex, ANewIndex: Integer) of object;
  TPaneHostTabEvent = procedure(Sender: TObject; AIndex: Integer) of object;
  TPaneHostTabContextEvent = procedure(Sender: TObject; AIndex: Integer;
    const AScreenPoint: TPointF) of object;
  TPaneHostTabDragMoveEvent = procedure(Sender: TObject; AIndex: Integer;
    const AScreenPoint: TPointF) of object;
  TPaneHostTabDragEndEvent = procedure(Sender: TObject; AIndex: Integer;
    const AScreenPoint: TPointF; var AHandled: Boolean) of object;
  TDesignChildrenLayoutMode = (dlmSplit, dlmAlign);
  TnbDockingTabPosition = (dtpTop, dtpBottom, dtpLeft, dtpRight);
  TnbDockingTabTextDirection = (ttdAuto, ttdHorizontal, ttdVertical);

  TnbDockingPaneHost = class;

  (* Drag заголовка карточки обрабатывается host-ом и также транслируется наружу. *)
  TPaneHeaderDragEvent = procedure(ASender: TnbDockingPaneHost; ALeaf: TPaneLeaf;
    APhase: TPaneHeaderDragPhase; const AScreenPt: TPointF) of object;

  (* Какой split режет сплиттер и индекс ребёнка-соседа слева/сверху. *)
  TSplitterInfo = class
  public
    Split: TPaneSplit;
    LeftChildIndex: Integer;
    constructor Create(ASplit: TPaneSplit; ALeftIdx: Integer);
  end;

  TPaneHostTab = class
  private
    FCloseIdentity: IInterface;
    FClosing: Boolean;
  public
    Caption: string;
    CustomCaption: Boolean;
    Tree: TPaneTree;
    ActiveLeaf: TPaneLeaf;
    constructor Create(const ACaption: string);
    destructor Destroy; override;
  end;

  (* Элемент сайдбара focus-mode — клик переключает активный лист. *)
  TPaneFocusItem = class(TRectangle)
  public
    Leaf: TPaneLeaf;
  end;

  TnbDockingPaneHost = class(TLayout)
  private
    FTree: TPaneTree;
    FActiveLeaf: TPaneLeaf;
    FTabs: TObjectList<TPaneHostTab>;
    FDeferredTabClose: IInterface;
    FActiveTabIndex: Integer;
    FTabButtons: TObjectList<TRectangle>;
    FWorkspaceLayout: TLayout;
    FTabBar: TRectangle;
    FTabBarHost: TControl;
    FAddButton: TRectangle;
    FAddGlyph: TText;
    FRootLayout: TLayout;
    FBuilding: Boolean;
    FRebuildingDesignChildren: Boolean;
    FBackgroundColor: TAlphaColor;
    FTabBarColor: TAlphaColor;
    FTabBarSize: Single;
    FTabActiveColor: TAlphaColor;
    FTabInactiveColor: TAlphaColor;
    FTabHoverColor: TAlphaColor;
    FTabTextColor: TAlphaColor;
    FAccentColor: TAlphaColor;
    FSplitterSize: Single;
    FSplitterColor: TAlphaColor;
    FSplitterCovers: TList<TRectangle>;
    FAutoMatchBg: Boolean;
    FBackgroundRect: TRectangle;
    FSplitterInfos: TObjectList<TSplitterInfo>;
    FDesignSplitters: TObjectList<TSplitter>;
    FAlignedDesignChildrenReady: Boolean;
    FLegacyLeafFrameThickness: Single;
    FLegacyLeafFrameColor: TAlphaColor;
    FLegacyActiveLeafFrameColor: TAlphaColor;
    FLegacyHeaderHeight: Single;
    FAutoBuildDesignChildren: Boolean;
    FDesignChildrenOrientation: TPaneOrientation;
    FDesignChildrenLayoutMode: TDesignChildrenLayoutMode;
    FVisibleTabs: Boolean;
    FShowAddButton: Boolean;
    FTabPosition: TnbDockingTabPosition;
    FTabTextDirection: TnbDockingTabTextDirection;
    FDropOverlay: TDockingDropOverlay;
    FDragSourceLeaf: TPaneLeaf;
    FCurrentDropLeaf: TPaneLeaf;
    FCurrentDropHit: TDropHitResult;
    FCurrentDropIsRoot: Boolean;
    {$IFDEF MACOS}
    FTabDragTimer: TTimer;
    FTabDragIdentity: IInterface;
    FTabDragLastPoint: TPointF;
    {$ENDIF}
    FTabDragIndex: Integer;
    FTabDragStartX: Single;
    FTabDragStartY: Single;
    FTabDragActive: Boolean;
    FTabDragTargetLeaf: TPaneLeaf;
    FTabDragHit: TDropHitResult;
    FTabDragTargetIsRoot: Boolean;
    FOnContentNeeded: TContentFactoryEvent;
    FOnAddRequested: TNotifyEvent;
    FOnActiveLeafChanged: TActiveLeafChangeEvent;
    FOnContentHeaderChanged: TContentHeaderChangeEvent;
    FOnActiveTabChanged: TPaneHostTabChangeEvent;
    FOnTabClosed: TPaneHostTabEvent;
    FOnTabInvoked: TPaneHostTabEvent;
    FOnTabContext: TPaneHostTabContextEvent;
    FOnTabDragMove: TPaneHostTabDragMoveEvent;
    FOnTabDragEnd: TPaneHostTabDragEndEvent;
    FOnHeaderDrag: TPaneHeaderDragEvent;
    FOnFocusModeChanged: TNotifyEvent;
    FFocusMode: Boolean;
    FFocusChangedMessageId: Integer;

    procedure HandleFormFocusChanged(const Sender: TObject;
      const AMessage: TMessage);
    procedure HandleTreeChanged(Sender: TPaneTree);
    procedure HandleContentSplitRequest(Sender: TnbDockingPaneContent;
      ADirection: TSplitDirection);
    procedure HandleContentCloseRequest(Sender: TnbDockingPaneContent);
    procedure HandleContentActivateRequest(Sender: TnbDockingPaneContent);
    procedure HandleContentHeaderChanged(Sender: TnbDockingPaneContent);
    procedure HandleContentHeaderDrag(ASender: TnbDockingPaneContent;
      APhase: TPaneHeaderDragPhase; const AScreenPt: TPointF);
    procedure PaneHeaderDragBegin(ALeaf: TPaneLeaf);
    procedure PaneHeaderDragUpdate(const AScreenPt: TPointF);
    procedure PaneHeaderDragEnd(const AScreenPt: TPointF);
    procedure ClearDropOverlay;
    function IsPointOverTabBar(const AScreenPt: TPointF): Boolean;
    procedure SetTabBarDropHighlight(AValue: Boolean);
    function RootBounds: TRectF;
    function TryShowRootDrop(const ALocalPt: TPointF;
      out AHit: TDropHitResult): Boolean;
    function IsEmptyTab(ATab: TPaneHostTab): Boolean;
    function NextPaneCaption: string;
    function NextGroupCaption: string;
    function CreateDefaultContent: TnbDockingPaneContent;
    procedure EnsurePrimaryTab;
    procedure ExtractTab(AIndex: Integer; out ACaption: string;
      out AActiveLeaf: TPaneLeaf; out ANode: TPaneNode);
    function AdoptTab(const ACaption: string; var ANode: TPaneNode;
      AActiveLeaf: TPaneLeaf): Integer;
    function AdoptAtPoint(const AScreenPoint: TPointF; var ANode: TPaneNode;
      AActiveLeaf: TPaneLeaf): Boolean;
    procedure SaveActiveTabState;
    function CaptionForTab(ATab: TPaneHostTab; const AFallback: string): string;
    function CountGroupPanes(ATree: TPaneTree): Integer;
    function FirstGroupPaneLeaf(ATree: TPaneTree): TPaneLeaf;
    procedure UpdateTabCaptionFromTree(ATab: TPaneHostTab);
    procedure ActivateTabIndex(AIndex: Integer);
    function PrepareClose(var AIndex: Integer; ALeaf: TPaneLeaf): Boolean;
    procedure RemoveActiveTabIfEmpty;
    procedure UpdateTabButtonStates;
    procedure RebuildTabButtons;
    procedure LayoutTabButtons;
    procedure LayoutTabBarChildren;
    procedure HandleTabBarResize(Sender: TObject);
    procedure HandleTabButtonMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleTabButtonMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Single);
    procedure HandleTabButtonMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleTabButtonDblClick(Sender: TObject);
    procedure HandleTabButtonMouseEnter(Sender: TObject);
    procedure HandleTabButtonMouseLeave(Sender: TObject);
    procedure UpdateTabDrag(const AScreenPt: TPointF);
    procedure FinishTabDrag(const AScreenPt: TPointF);
    {$IFDEF MACOS}
    procedure CheckTabDragRelease(Sender: TObject);
    {$ENDIF}
    procedure CancelTabDrag;
    function SplitAt(ATarget: TPaneLeaf; ADirection: TSplitDirection;
      ANewContent: TnbDockingPaneContent): TPaneLeaf;
    procedure HandleTabCloseButtonMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleTabCloseButtonMouseEnter(Sender: TObject);
    procedure HandleTabCloseButtonMouseLeave(Sender: TObject);
    procedure HandleAddButtonClick(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleAddButtonMouseEnter(Sender: TObject);
    procedure HandleAddButtonMouseLeave(Sender: TObject);
    procedure HandleSplitLayoutResize(Sender: TObject);
    procedure HandleSplitterMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);

    procedure WireContent(AContent: TnbDockingPaneContent);
    procedure UnwireContent(AContent: TnbDockingPaneContent);
    function ContainsNestedHost(AContent: TnbDockingPaneContent): Boolean;
    procedure NormalizeContainerContent(AContent: TnbDockingPaneContent);
    procedure RebuildTreeFromDesignChildren;
    function TryReadDesignChildSizes(AContents: TList<TnbDockingPaneContent>;
      AOrientation: TPaneOrientation; out ASizes: TArray<Single>): Boolean;
    function TryReadRootSplitSizes(AContents: TList<TnbDockingPaneContent>;
      AOrientation: TPaneOrientation; out ASizes: TArray<Single>): Boolean;
    procedure ApplyDesignChildSizesToRootSplit(
      AContents: TList<TnbDockingPaneContent>);
    procedure CollectDirectContents(AContents: TList<TnbDockingPaneContent>);
    procedure LayoutDirectChildren(AContents: TList<TnbDockingPaneContent>;
      AInteractiveSplitters: Boolean);
    procedure LayoutDesignChildren(AContents: TList<TnbDockingPaneContent>);
    procedure LayoutAlignedDesignChildren(AContents: TList<TnbDockingPaneContent>);
    procedure AddAlignedSplitterFor(AContent: TnbDockingPaneContent);
    procedure LayoutLoadedSplitters(AContents: TList<TnbDockingPaneContent>);
    procedure DetachAllContents;
    procedure RebuildVisualTree;
    procedure RebuildFocusVisualTree;
    procedure RefreshFocusSidebar;
    function BuildNode(ANode: TPaneNode; AContainer: TFmxObject;
      AAlign: TAlignLayout; ASize: Single): TFmxObject;
    function BuildLeaf(ALeaf: TPaneLeaf; AContainer: TFmxObject;
      AAlign: TAlignLayout; ASize: Single): TLayout;
    function BuildSplit(ASplit: TPaneSplit; AContainer: TFmxObject;
      AAlign: TAlignLayout; ASize: Single): TLayout;
    function CountSplitters(AContainer: TFmxObject): Integer;
    function NodeAllowsResize(ANode: TPaneNode;
      AOrientation: TPaneOrientation): Boolean;
    function NodeMinSize(ANode: TPaneNode;
      AOrientation: TPaneOrientation): Single;
    function CanResizeBetween(ASplit: TPaneSplit; ALeftIdx: Integer): Boolean;
    procedure RecalcSplitChildSizes(ASplit: TPaneSplit; ASplitLayout: TLayout);
    procedure RecalcSplitProportions(ASplit: TPaneSplit; AContainer: TLayout);
    function FindLeafByContent(AContent: TnbDockingPaneContent): TPaneLeaf;
    function FindSlotFor(AContainer: TFmxObject; ALeaf: TPaneLeaf): TLayout;
    procedure InternalSetActive(ALeaf: TPaneLeaf);
    procedure SetActiveLeaf(AValue: TPaneLeaf);
    procedure ValidateFocusMode;
    procedure SetFocusMode(AValue: Boolean);
    procedure SetBackgroundColor(AValue: TAlphaColor);
    procedure SetTabBarColor(AValue: TAlphaColor);
    procedure SetTabBarSize(AValue: Single);
    procedure SetTabActiveColor(AValue: TAlphaColor);
    procedure SetTabInactiveColor(AValue: TAlphaColor);
    procedure SetTabHoverColor(AValue: TAlphaColor);
    procedure SetTabTextColor(AValue: TAlphaColor);
    procedure SetAccentColor(AValue: TAlphaColor);
    procedure SyncBgFromContent(AContent: TnbDockingPaneContent);
    procedure HandleFocusItemMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure SetAutoBuildDesignChildren(AValue: Boolean);
    procedure SetDesignChildrenOrientation(AValue: TPaneOrientation);
    procedure SetDesignChildrenLayoutMode(AValue: TDesignChildrenLayoutMode);
    procedure SetVisibleTabs(AValue: Boolean);
    procedure SetShowAddButton(AValue: Boolean);
    procedure SetTabPosition(AValue: TnbDockingTabPosition);
    procedure SetTabTextDirection(AValue: TnbDockingTabTextDirection);
    procedure UpdateTabBarChrome;
    function GetActiveTabIndex: Integer;
  protected
    procedure Loaded; override;
    procedure Resize; override;
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
    procedure DoAddObject(const AObject: TFmxObject); override;
    procedure DoRemoveObject(const AObject: TFmxObject); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure SetInitialContent(AContent: TnbDockingPaneContent);
    procedure ReplaceTreeRoot(ANode: TPaneNode; AActiveLeaf: TPaneLeaf = nil);
    procedure ReplaceTabTree(AIndex: Integer; ANode: TPaneNode;
      AActiveLeaf: TPaneLeaf = nil);
    function SplitRoot(ADirection: TSplitDirection;
      ANewContent: TnbDockingPaneContent): TPaneLeaf;
    function SplitTabInBackground(AIndex: Integer; ADirection: TSplitDirection;
      ANewContent: TnbDockingPaneContent): TPaneLeaf;
    function SplitActive(ADirection: TSplitDirection;
      ANewContent: TnbDockingPaneContent = nil): TPaneLeaf;
    procedure SetLeafLogicalSize(ALeaf: TPaneLeaf; ASize: Single);
    procedure CloseActive;
    procedure ActivateContent(AContent: TnbDockingPaneContent);
    procedure SetWorkspaceContentVisible(AVisible: Boolean);
    function IsEmpty: Boolean;

    (* В отличие от CloseActive — контент НЕ уничтожается, лист удаляется
       из дерева; для drag-drop переноса в другой хост. *)
    function TakeActiveContent: TnbDockingPaneContent;
    function TakeLeafContent(ALeaf: TPaneLeaf): TnbDockingPaneContent;

    procedure NotifyHeaderDrag(ALeaf: TPaneLeaf; APhase: TPaneHeaderDragPhase;
      const AScreenPt: TPointF);
    procedure EnterFocusMode;
    procedure ExitFocusMode;
    procedure ToggleFocusMode;
    function ActiveLeafContent: TnbDockingPaneContent;
    function ActiveLeafBounds: TRectF;
    function FindLeafAt(const APt: TPointF): TPaneLeaf;
    function LeafBounds(ALeaf: TPaneLeaf): TRectF;
    function TabCount: Integer;
    function AddTab(const ACaption: string = 'New tab'): Integer;
    function AddTabWithContent(const ACaption: string;
      AContent: TnbDockingPaneContent): Integer;
    function AddTabWithTree(const ACaption: string; ANode: TPaneNode;
      AActiveLeaf: TPaneLeaf = nil): Integer;
    function MoveTabTo(AIndex: Integer; ATarget: TnbDockingPaneHost;
      const ADropPoint: TPointF; AAsTab: Boolean): Boolean;
    function TakeTabTree(AIndex: Integer; out ACaption: string;
      out AActiveLeaf: TPaneLeaf): TPaneNode;
    procedure UpdateExternalTabDrag(const AScreenPoint: TPointF);
    procedure CancelExternalTabDrag;
    // True with index -1 denotes free strip space, including the add button.
    function TryTabDropAt(const AScreenPoint: TPointF; out AIndex: Integer): Boolean;
    function IsScreenPointOverTabBar(
      const AScreenPoint: TPointF): Boolean;
    function DockTreeAtScreenPoint(const AScreenPoint: TPointF;
      ANode: TPaneNode; AActiveLeaf: TPaneLeaf = nil): Boolean;
    procedure ActivateTab(AIndex: Integer);
    procedure CloseTab(AIndex: Integer);
    function TabCaption(AIndex: Integer): string;
    function TabTree(AIndex: Integer): TPaneTree;
    function TabActiveLeaf(AIndex: Integer): TPaneLeaf;
    function TabActiveContent(AIndex: Integer): TnbDockingPaneContent;
    procedure SetTabBarHost(AHost: TControl);
    procedure RefreshTabLayout;

    property Tree: TPaneTree read FTree;
    property ActiveLeaf: TPaneLeaf read FActiveLeaf write SetActiveLeaf;
    property ActiveTabIndex: Integer read GetActiveTabIndex;
    property FocusMode: Boolean read FFocusMode write SetFocusMode;
    property TabBarControl: TRectangle read FTabBar;
    property AddButtonControl: TRectangle read FAddButton;
  published
    property BackgroundColor: TAlphaColor read FBackgroundColor
      write SetBackgroundColor;
    property TabBarColor: TAlphaColor read FTabBarColor write SetTabBarColor;
    property TabBarSize: Single read FTabBarSize write SetTabBarSize;
    property TabActiveColor: TAlphaColor read FTabActiveColor
      write SetTabActiveColor;
    property TabInactiveColor: TAlphaColor read FTabInactiveColor
      write SetTabInactiveColor;
    property TabHoverColor: TAlphaColor read FTabHoverColor
      write SetTabHoverColor;
    property TabTextColor: TAlphaColor read FTabTextColor write SetTabTextColor;
    property AccentColor: TAlphaColor read FAccentColor write SetAccentColor;
    property SplitterSize: Single read FSplitterSize write FSplitterSize;
    property SplitterColor: TAlphaColor read FSplitterColor write FSplitterColor;
    property LeafFrameThickness: Single read FLegacyLeafFrameThickness
      write FLegacyLeafFrameThickness stored False;
    property LeafFrameColor: TAlphaColor read FLegacyLeafFrameColor
      write FLegacyLeafFrameColor stored False;
    property ActiveLeafFrameColor: TAlphaColor read FLegacyActiveLeafFrameColor
      write FLegacyActiveLeafFrameColor stored False;
    property HeaderHeight: Single read FLegacyHeaderHeight
      write FLegacyHeaderHeight stored False;
    property AutoMatchBg: Boolean read FAutoMatchBg write FAutoMatchBg;
    property AutoBuildDesignChildren: Boolean read FAutoBuildDesignChildren
      write SetAutoBuildDesignChildren default True;
    property DesignChildrenOrientation: TPaneOrientation
      read FDesignChildrenOrientation write SetDesignChildrenOrientation
      default poHorizontal;
    property DesignChildrenLayoutMode: TDesignChildrenLayoutMode
      read FDesignChildrenLayoutMode write SetDesignChildrenLayoutMode
      default dlmSplit;
    property VisibleTabs: Boolean read FVisibleTabs write SetVisibleTabs
      default False;
    property ShowAddButton: Boolean read FShowAddButton write SetShowAddButton
      default True;
    property TabPosition: TnbDockingTabPosition read FTabPosition
      write SetTabPosition default dtpTop;
    property TabTextDirection: TnbDockingTabTextDirection
      read FTabTextDirection write SetTabTextDirection default ttdAuto;
    property OnContentNeeded: TContentFactoryEvent read FOnContentNeeded
      write FOnContentNeeded;
    property OnAddRequested: TNotifyEvent read FOnAddRequested
      write FOnAddRequested;
    property OnActiveLeafChanged: TActiveLeafChangeEvent
      read FOnActiveLeafChanged write FOnActiveLeafChanged;
    property OnContentHeaderChanged: TContentHeaderChangeEvent
      read FOnContentHeaderChanged write FOnContentHeaderChanged;
    property OnActiveTabChanged: TPaneHostTabChangeEvent
      read FOnActiveTabChanged write FOnActiveTabChanged;
    property OnTabClosed: TPaneHostTabEvent read FOnTabClosed
      write FOnTabClosed;
    property OnTabInvoked: TPaneHostTabEvent read FOnTabInvoked
      write FOnTabInvoked;
    property OnTabContext: TPaneHostTabContextEvent read FOnTabContext
      write FOnTabContext;
    property OnTabDragMove: TPaneHostTabDragMoveEvent read FOnTabDragMove
      write FOnTabDragMove;
    property OnTabDragEnd: TPaneHostTabDragEndEvent read FOnTabDragEnd
      write FOnTabDragEnd;
    property OnHeaderDrag: TPaneHeaderDragEvent read FOnHeaderDrag
      write FOnHeaderDrag;
    property OnFocusModeChanged: TNotifyEvent read FOnFocusModeChanged
      write FOnFocusModeChanged;
  end;

implementation

uses
  FMX.Forms
  {$IFDEF MACOS}
  , FMX.Platform, Macapi.AppKit, Macapi.Helpers
  {$ENDIF}
  ;

type
  TControlAccess = class(TControl);
  {$IFDEF MACOS}
  // Cocoa FMX forwards the activation click only to automatic-drag controls.
  // Keep the host's existing mouse-driven drag; do not start native drag/drop.
  TPaneTabButton = class(TRectangle)
  protected
    procedure BeginAutoDrag; override;
  end;
  {$ENDIF}
  TPaneFocusSidebar = class(TLayout);

  IDeferredTabClose = interface
    ['{AC3841BB-4377-43BC-9AE6-6B40867DF279}']
    function IndexOf(const AIdentity: IInterface): Integer;
    procedure Request(const AIdentity: IInterface);
    procedure Deliver(const AIdentity: IInterface);
    procedure Stop;
  end;

  TCloseCheckedContents = class(TComponent)
  private
    FItems: TList<TnbDockingPaneContent>;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create; reintroduce;
    destructor Destroy; override;
    function Next(ATree: TPaneTree): TnbDockingPaneContent;
  end;

  TDeferredTabClose = class(TInterfacedObject, IDeferredTabClose)
  private
    FHost: TnbDockingPaneHost;
    function IndexOf(const AIdentity: IInterface): Integer;
    function MayClose(const AIdentity: IInterface): Boolean;
  public
    constructor Create(AHost: TnbDockingPaneHost);
    procedure Request(const AIdentity: IInterface);
    procedure Deliver(const AIdentity: IInterface);
    procedure Stop;
  end;

constructor TCloseCheckedContents.Create;
begin
  inherited Create(nil);
  FItems := TList<TnbDockingPaneContent>.Create;
end;

destructor TCloseCheckedContents.Destroy;
begin
  if FItems <> nil then
    for var Content in FItems do Content.RemoveFreeNotification(Self);
  FreeAndNil(FItems);
  inherited;
end;

procedure TCloseCheckedContents.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (FItems <> nil) then
    FItems.Remove(TnbDockingPaneContent(AComponent));
end;

function TCloseCheckedContents.Next(ATree: TPaneTree): TnbDockingPaneContent;
var Candidate: TnbDockingPaneContent;
begin
  Candidate := nil;
  if ATree <> nil then
    ATree.EnumerateLeaves(
      procedure(Leaf: TPaneLeaf)
      begin
        if (Candidate = nil) and (Leaf.Content <> nil) and
           (FItems.IndexOf(Leaf.Content) < 0) then Candidate := Leaf.Content;
      end);
  Result := Candidate;
  if Result <> nil then
  begin
    FItems.Add(Result);
    Result.FreeNotification(Self);
  end;
end;

constructor TDeferredTabClose.Create(AHost: TnbDockingPaneHost);
begin
  inherited Create;
  FHost := AHost;
end;

procedure TDeferredTabClose.Request(const AIdentity: IInterface);
var State: IDeferredTabClose; Identity: IInterface;
begin
  if (FHost = nil) or (AIdentity = nil) or not MayClose(AIdentity) then Exit;
  State := Self;
  Identity := AIdentity;
  // Retain cancellable state and identity, never a host or tab object pointer.
  TThread.ForceQueue(nil,
    procedure
    begin
      State.Deliver(Identity);
    end);
end;

function TDeferredTabClose.IndexOf(const AIdentity: IInterface): Integer;
begin
  Result := -1;
  if (FHost = nil) or (csDestroying in FHost.ComponentState) or
     (FHost.FTabs = nil) then Exit;
  for var I := 0 to FHost.FTabs.Count - 1 do
    if FHost.FTabs[I].FCloseIdentity = AIdentity then Exit(I);
end;

function TDeferredTabClose.MayClose(const AIdentity: IInterface): Boolean;
var Host: TnbDockingPaneHost; Index: Integer; Content: TnbDockingPaneContent;
  Checked: TCloseCheckedContents;
begin
  Result := False;
  Host := FHost;
  if Host = nil then Exit;
  Checked := TCloseCheckedContents.Create;
  try
    // CanClose may restore/move an editor or remove a pane. Resolve identity
    // and current members again after each query; never keep a leaf/index.
    while FHost = Host do
    begin
      Index := IndexOf(AIdentity);
      if Index < 0 then Exit;
      Content := Checked.Next(Host.FTabs[Index].Tree);
      if Content = nil then Exit(True);
      if not Content.CanClose then Exit;
    end;
  finally
    Checked.Free;
  end;
end;

procedure TDeferredTabClose.Deliver(const AIdentity: IInterface);
var Index: Integer;
begin
  if not MayClose(AIdentity) then Exit;
  Index := IndexOf(AIdentity);
  if Index >= 0 then FHost.CloseTab(Index);
end;

procedure TDeferredTabClose.Stop;
begin
  FHost := nil;
end;


function BlendAlphaColor(A, B: TAlphaColor; AWeight: Single): TAlphaColor;
var
  W, IW: Single;
  AA, AR, AG, AB, BA, BR, BG, BB: Integer;
  CA, CR, CG, CB: Integer;
begin
  if AWeight < 0 then W := 0
  else if AWeight > 1 then W := 1
  else W := AWeight;
  IW := 1 - W;

  AA := (A shr 24) and $FF;
  AR := (A shr 16) and $FF;
  AG := (A shr 8) and $FF;
  AB := A and $FF;
  BA := (B shr 24) and $FF;
  BR := (B shr 16) and $FF;
  BG := (B shr 8) and $FF;
  BB := B and $FF;

  CA := Round(AA * W + BA * IW);
  CR := Round(AR * W + BR * IW);
  CG := Round(AG * W + BG * IW);
  CB := Round(AB * W + BB * IW);
  Result := TAlphaColor((CA shl 24) or (CR shl 16) or (CG shl 8) or CB);
end;

{ TSplitterInfo }

constructor TSplitterInfo.Create(ASplit: TPaneSplit; ALeftIdx: Integer);
begin
  inherited Create;
  Split := ASplit;
  LeftChildIndex := ALeftIdx;
end;

{ TPaneHostTab }

constructor TPaneHostTab.Create(const ACaption: string);
begin
  inherited Create;
  Caption := ACaption;
  FCloseIdentity := TInterfacedObject.Create;
  CustomCaption := False;
  Tree := TPaneTree.Create;
  ActiveLeaf := nil;
end;

destructor TPaneHostTab.Destroy;
begin
  Tree.Free;
  inherited;
end;

{$IFDEF MACOS}
procedure TPaneTabButton.BeginAutoDrag;
var
  MouseService: IFMXMouseService;
  P: TPointF;
  Event: NSEvent;
  Shift: TShiftState;
begin
  if not TPlatformServices.Current.SupportsPlatformService(IFMXMouseService,
    MouseService) then Exit;
  P := ScreenToLocal(MouseService.GetMousePos);
  Shift := [ssLeft];
  Event := TNSApplication.Wrap(TNSApplication.OCClass.sharedApplication).currentEvent;
  if Event <> nil then
  begin
    if Event.modifierFlags and NSShiftKeyMask <> 0 then Include(Shift, ssShift);
    if Event.modifierFlags and NSControlKeyMask <> 0 then Include(Shift, ssCtrl);
    if Event.modifierFlags and NSAlternateKeyMask <> 0 then Include(Shift, ssAlt);
    if Event.modifierFlags and NSCommandKeyMask <> 0 then Include(Shift, ssCommand);
    if Event.clickCount = 2 then Include(Shift, ssDouble);
  end;
  MouseDown(TMouseButton.mbLeft, Shift, P.X, P.Y);
end;
{$ENDIF}

{ TnbDockingPaneHost }

constructor TnbDockingPaneHost.Create(AOwner: TComponent);
begin
  inherited;
  Align := TAlignLayout.Client;

  FTabs := TObjectList<TPaneHostTab>.Create(True);
  FTabButtons := TObjectList<TRectangle>.Create(True);
  FActiveTabIndex := -1;
  FTree := nil;
  EnsurePrimaryTab;

  FBuilding := False;
  FRebuildingDesignChildren := False;
  (* Прозрачно по умолчанию — сквозь зазоры виден фон формы-хоста.
     Карточки рисуют свой фон сами. *)
  FBackgroundColor := TAlphaColor(0);
  FTabBarColor := TAlphaColor($FFE5E5E5);
  FTabBarSize := PANE_TAB_BAR_HEIGHT;
  FTabActiveColor := TAlphaColor($FFFFFFFF);
  FTabInactiveColor := TAlphaColor($FFD0D0D0);
  FTabHoverColor := TAlphaColor($FFEEEEEE);
  FTabTextColor := TAlphaColor($FF202020);
  FAccentColor := TAlphaColor($FF3D6FB5);
  FSplitterSize := 4.0;
  FSplitterColor := TAlphaColor(0);
  FSplitterCovers := TList<TRectangle>.Create;
  FAutoMatchBg := False;
  FSplitterInfos := TObjectList<TSplitterInfo>.Create(True);
  FDesignSplitters := TObjectList<TSplitter>.Create(True);
  FAutoBuildDesignChildren := True;
  FDesignChildrenOrientation := poHorizontal;
  FDesignChildrenLayoutMode := dlmSplit;
  FVisibleTabs := False;
  FShowAddButton := True;
  FTabPosition := dtpTop;
  FTabTextDirection := ttdAuto;

  FWorkspaceLayout := TLayout.Create(Self);
  FWorkspaceLayout.Parent := Self;

  FWorkspaceLayout.Stored := False;
  FWorkspaceLayout.Locked := True;
  FWorkspaceLayout.Align := TAlignLayout.Client;
  FWorkspaceLayout.HitTest := True;

  FTabBar := TRectangle.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Stored := False;
  FTabBar.Locked := True;
  FTabBar.Align := TAlignLayout.None;
  FTabBar.Visible := False;
  FTabBar.ClipChildren := True;
  FTabBar.OnResize := HandleTabBarResize;
{$IFDEF LINUX}
  FTabBar.HitTest := True;
{$ELSE}
  FTabBar.HitTest := False;
{$ENDIF}
  FTabBar.Fill.Kind := TBrushKind.Solid;
  FTabBar.Fill.Color := FTabBarColor;
  FTabBar.Stroke.Kind := TBrushKind.None;

  FAddButton := TRectangle.Create(Self);
  FAddButton.Parent := FTabBar;
  FAddButton.Stored := False;
  FAddButton.Locked := True;
  FAddButton.Align := TAlignLayout.None;
  FAddButton.Width := PANE_TAB_ADD_BUTTON_WIDTH;
  FAddButton.Height := PANE_TAB_ADD_BUTTON_WIDTH - 10;
  FAddButton.Fill.Kind := TBrushKind.None;
  FAddButton.Stroke.Kind := TBrushKind.None;
  FAddButton.XRadius := 6;
  FAddButton.YRadius := 6;
  FAddButton.HitTest := True;
  FAddButton.OnMouseDown := HandleAddButtonClick;
  FAddButton.OnMouseEnter := HandleAddButtonMouseEnter;
  FAddButton.OnMouseLeave := HandleAddButtonMouseLeave;

  FAddGlyph := TText.Create(Self);
  FAddGlyph.Parent := FAddButton;
  FAddGlyph.Stored := False;
  FAddGlyph.Locked := True;
  FAddGlyph.Align := TAlignLayout.Client;
  FAddGlyph.Text := PANE_TAB_ICON_ADD;
  FAddGlyph.TextSettings.HorzAlign := TTextAlign.Center;
  FAddGlyph.TextSettings.VertAlign := TTextAlign.Center;
  FAddGlyph.TextSettings.Font.Family := PANE_TAB_ICON_FONT;
  FAddGlyph.TextSettings.Font.Size := 15;
  FAddGlyph.TextSettings.FontColor := FTabTextColor;
  FAddGlyph.HitTest := False;

  FDropOverlay := TDockingDropOverlay.Create(Self);
  FDropOverlay.Parent := Self;
  FDropOverlay.Stored := False;
  FDropOverlay.Locked := True;
  FDropOverlay.HideOverlay;
  FDragSourceLeaf := nil;
  FCurrentDropLeaf := nil;
  FCurrentDropHit := NoZone;
  FCurrentDropIsRoot := False;
  FTabDragIndex := -1;
  FTabDragStartX := 0;
  FTabDragStartY := 0;
  FTabDragActive := False;
  FTabDragTargetLeaf := nil;
  FTabDragHit := NoZone;
  FTabDragTargetIsRoot := False;

  FBackgroundRect := TRectangle.Create(Self);
  FBackgroundRect.Parent := FWorkspaceLayout;
  FBackgroundRect.Stored := False;
  FBackgroundRect.Locked := True;
  FBackgroundRect.Align := TAlignLayout.Contents;
  FBackgroundRect.Fill.Kind := TBrushKind.Solid;
  FBackgroundRect.Fill.Color := FBackgroundColor;
  FBackgroundRect.Stroke.Kind := TBrushKind.None;
  FBackgroundRect.HitTest := False;
  FBackgroundRect.SendToBack;

  FRootLayout := TLayout.Create(Self);
  FRootLayout.Parent := FWorkspaceLayout;
  FRootLayout.Stored := False;
  FRootLayout.Locked := True;
  FRootLayout.Align := TAlignLayout.Client;
  FRootLayout.Visible := False;
  FRootLayout.HitTest := True;
  UpdateTabBarChrome;

  FFocusChangedMessageId := TMessageManager.DefaultManager.SubscribeToMessage(
    TFormChangingFocusControl, HandleFormFocusChanged);
end;

procedure TnbDockingPaneHost.Loaded;
begin
  inherited;
  if (csDesigning in ComponentState) or (FTree.Root = nil) then
    RebuildTreeFromDesignChildren;
end;

procedure TnbDockingPaneHost.Resize;
var
  Contents: TList<TnbDockingPaneContent>;
begin
  inherited;
  UpdateTabBarChrome;

  if (csLoading in ComponentState)
     or (not FAutoBuildDesignChildren)
     or FBuilding
     or FRebuildingDesignChildren then
    Exit;


  if (FDesignChildrenLayoutMode = dlmAlign)
     and (not (csDesigning in ComponentState))
     and FAlignedDesignChildrenReady then
    Exit;

  if (not (csDesigning in ComponentState)) and (FTree.Root = nil) then
  begin
    RebuildTreeFromDesignChildren;
    Exit;
  end;

  if (FTree.Root = nil) or ((FRootLayout <> nil) and FRootLayout.Visible) then
    Exit;

  Contents := TList<TnbDockingPaneContent>.Create;
  try
    CollectDirectContents(Contents);
    if Contents.Count = 0 then Exit;

    if FDesignChildrenLayoutMode = dlmAlign then
    begin
      LayoutAlignedDesignChildren(Contents);
      Exit;
    end;

    if csDesigning in ComponentState then
      LayoutDesignChildren(Contents)
    else
      LayoutLoadedSplitters(Contents);
  finally
    Contents.Free;
  end;
end;

procedure TnbDockingPaneHost.DoAddObject(const AObject: TFmxObject);
begin
  inherited;

  if (csDesigning in ComponentState)
     and (AObject is TnbDockingPaneContent)
     and FAutoBuildDesignChildren
     and not (csLoading in ComponentState)
     and not FBuilding
     and not FRebuildingDesignChildren then
    RebuildTreeFromDesignChildren;
end;

procedure TnbDockingPaneHost.DoRemoveObject(const AObject: TFmxObject);
begin
  inherited;
  if (csDesigning in ComponentState)
     and (AObject is TnbDockingPaneContent)
     and FAutoBuildDesignChildren
     and not (csLoading in ComponentState)
     and not FBuilding
     and not FRebuildingDesignChildren then
    RebuildTreeFromDesignChildren;
end;

destructor TnbDockingPaneHost.Destroy;
begin
  {$IFDEF MACOS}
  FreeAndNil(FTabDragTimer);
  {$ENDIF}
  if FDeferredTabClose <> nil then
    (FDeferredTabClose as IDeferredTabClose).Stop;
  FDeferredTabClose := nil;
  if FTabBarHost <> nil then
  begin
    FTabBarHost.RemoveFreeNotification(Self);
    FTabBarHost := nil;
  end;
  if FFocusChangedMessageId <> 0 then
  begin
    TMessageManager.DefaultManager.Unsubscribe(
      TFormChangingFocusControl, FFocusChangedMessageId);
    FFocusChangedMessageId := 0;
  end;
  FOnTabInvoked := nil;
  FOnFocusModeChanged := nil;
  FOnHeaderDrag := nil;
  FOnTabClosed := nil;
  FOnActiveTabChanged := nil;
  FDesignSplitters.Free;
  FSplitterInfos.Free;
  FSplitterCovers.Free;
  FTabButtons.Free;
  FTabs.Free;
  inherited;
end;

procedure TnbDockingPaneHost.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FTabBarHost) then
  begin
    FTabBarHost := nil;
    if (FTabBar <> nil) and not (csDestroying in ComponentState) then
    begin
      FTabBar.Parent := Self;
      UpdateTabBarChrome;
    end;
  end;
end;

procedure TnbDockingPaneHost.HandleFormFocusChanged(const Sender: TObject;
  const AMessage: TMessage);
var
  FocusMessage: TFormChangingFocusControl;
  FocusObject: TFmxObject;
  Content: TnbDockingPaneContent;
  Leaf: TPaneLeaf;
begin
  if csDestroying in ComponentState then Exit;
  if (Sender is TComponent)
     and (csDestroying in TComponent(Sender).ComponentState) then Exit;
  if FTree = nil then Exit;
  if not (AMessage is TFormChangingFocusControl) then Exit;
  FocusMessage := TFormChangingFocusControl(AMessage);
  if not FocusMessage.IsChanged then Exit;
  if FocusMessage.NewFocusedControl = nil then Exit;

  FocusObject := FocusMessage.NewFocusedControl.GetObject;
  while FocusObject <> nil do
  begin
    if FocusObject is TnbDockingPaneContent then
    begin
      Content := TnbDockingPaneContent(FocusObject);
      Leaf := FindLeafByContent(Content);
      if Leaf <> nil then
      begin
        InternalSetActive(Leaf);
        Exit;
      end;
    end;
    FocusObject := FocusObject.Parent;
  end;
end;

procedure TnbDockingPaneHost.WireContent(AContent: TnbDockingPaneContent);
begin
  AContent.OnSplitRequest := HandleContentSplitRequest;
  AContent.OnCloseRequest := HandleContentCloseRequest;
  AContent.OnActivateRequest := HandleContentActivateRequest;
  AContent.OnHeaderChanged := HandleContentHeaderChanged;
  AContent.OnHeaderDrag := HandleContentHeaderDrag;
  if not (csDesigning in ComponentState) then
    AContent.HeaderDragEnabled := True;
end;

procedure TnbDockingPaneHost.UnwireContent(AContent: TnbDockingPaneContent);
begin
  if AContent = nil then Exit;
  AContent.OnSplitRequest := nil;
  AContent.OnCloseRequest := nil;
  AContent.OnActivateRequest := nil;
  AContent.OnHeaderChanged := nil;
  AContent.OnHeaderDrag := nil;
end;

function TnbDockingPaneHost.ContainsNestedHost(
  AContent: TnbDockingPaneContent): Boolean;
var
  I: Integer;
begin
  Result := False;
  if AContent = nil then
    Exit;

  for I := 0 to AContent.ChildrenCount - 1 do
    if AContent.Children[I] is TnbDockingPaneHost then
      Exit(True);
end;

procedure TnbDockingPaneHost.NormalizeContainerContent(
  AContent: TnbDockingPaneContent);
begin
  if (AContent = nil) or not ContainsNestedHost(AContent) then
    Exit;

  AContent.HeaderVisible := False;
  AContent.Fill.Kind := TBrushKind.None;
  AContent.Stroke.Kind := TBrushKind.None;
  AContent.Stroke.Thickness := 0;
  AContent.Padding.Rect := RectF(0, 0, 0, 0);
  AContent.XRadius := 0;
  AContent.YRadius := 0;
end;

procedure TnbDockingPaneHost.RebuildTreeFromDesignChildren;
var
  Contents: TList<TnbDockingPaneContent>;
  SavedOnChanged: TPaneTreeChangeEvent;
  I: Integer;
  Content: TnbDockingPaneContent;
  NewLeaf: TPaneLeaf;
  Direction: TSplitDirection;
begin
  if (not FAutoBuildDesignChildren) or FBuilding or FRebuildingDesignChildren then
    Exit;

  Contents := TList<TnbDockingPaneContent>.Create;
  try
    CollectDirectContents(Contents);

    if Contents.Count = 0 then
    begin
      if (not (csDesigning in ComponentState)) and (FTree.Root <> nil) then
        Exit;
      FTree.Clear;
      FActiveLeaf := nil;
      FAlignedDesignChildrenReady := False;
      FDesignSplitters.Clear;
      if FTabs.Count > 0 then
      begin
        FTabs[0].Caption := '';
        FTabs[0].CustomCaption := False;
        RebuildTabButtons;
      end;
      Exit;
    end;

    if FDesignChildrenLayoutMode = dlmAlign then
    begin
      FRebuildingDesignChildren := True;
      SavedOnChanged := FTree.OnChanged;
      FTree.OnChanged := nil;
      try
        FTree.Clear;
        FActiveLeaf := nil;
        for I := 0 to Contents.Count - 1 do
        begin
          Content := Contents[I];
          NormalizeContainerContent(Content);
          WireContent(Content);
        end;
      finally
        FTree.OnChanged := SavedOnChanged;
        FRebuildingDesignChildren := False;
      end;
      LayoutAlignedDesignChildren(Contents);
      Exit;
    end;

    if FDesignChildrenOrientation = poVertical then
      Direction := sdBelow
    else
      Direction := sdRight;

    FRebuildingDesignChildren := True;
    SavedOnChanged := FTree.OnChanged;
    FTree.OnChanged := nil;
    try
      FTree.Clear;
      FActiveLeaf := nil;

      for I := 0 to Contents.Count - 1 do
      begin
        Content := Contents[I];
        NormalizeContainerContent(Content);
        WireContent(Content);

        if FTree.Root = nil then
          FActiveLeaf := FTree.SetRootContent(Content)
        else
        begin
          NewLeaf := FTree.SplitLeaf(FActiveLeaf, Direction, Content);
          FActiveLeaf := NewLeaf;
        end;
      end;
    finally
      FTree.OnChanged := SavedOnChanged;
      FRebuildingDesignChildren := False;
    end;

    ApplyDesignChildSizesToRootSplit(Contents);

    if csDesigning in ComponentState then
      LayoutDesignChildren(Contents)
    else
    begin
      InternalSetActive(FTree.FirstLeaf);
      if FTabs.Count > 0 then
        UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
      RebuildVisualTree;
      RebuildTabButtons;
      Exit;
    end;
    InternalSetActive(FTree.FirstLeaf);
    if FTabs.Count > 0 then
    begin
      UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
      RebuildTabButtons;
    end;
  finally
    Contents.Free;
  end;
end;

function TnbDockingPaneHost.TryReadDesignChildSizes(
  AContents: TList<TnbDockingPaneContent>; AOrientation: TPaneOrientation;
  out ASizes: TArray<Single>): Boolean;
var
  I: Integer;
  Sum, Value: Single;
begin
  Result := False;
  ASizes := nil;
  if AContents.Count = 0 then Exit;

  SetLength(ASizes, AContents.Count);
  Sum := 0;
  for I := 0 to AContents.Count - 1 do
  begin
    if AOrientation = poHorizontal then
      Value := AContents[I].Width
    else
      Value := AContents[I].Height;

    if Value <= 1 then
      Exit;

    ASizes[I] := Value;
    Sum := Sum + Value;
  end;

  Result := Sum > 0;
end;

function TnbDockingPaneHost.TryReadRootSplitSizes(
  AContents: TList<TnbDockingPaneContent>; AOrientation: TPaneOrientation;
  out ASizes: TArray<Single>): Boolean;
var
  I: Integer;
  Split: TPaneSplit;
  Sum: Single;
begin
  Result := False;
  ASizes := nil;

  if (AContents.Count = 0) or not (FTree.Root is TPaneSplit) then
    Exit;

  Split := TPaneSplit(FTree.Root);
  if (Split.Orientation <> AOrientation)
     or (Split.ChildCount <> AContents.Count) then
    Exit;

  SetLength(ASizes, AContents.Count);
  Sum := 0;
  for I := 0 to AContents.Count - 1 do
  begin
    ASizes[I] := Split.GetSize(I);
    Sum := Sum + ASizes[I];
  end;

  Result := Sum > 0;
end;

procedure TnbDockingPaneHost.ApplyDesignChildSizesToRootSplit(
  AContents: TList<TnbDockingPaneContent>);
var
  I: Integer;
  Sizes: TArray<Single>;
  Split: TPaneSplit;
begin
  if (AContents.Count < 2) or not (FTree.Root is TPaneSplit) then
    Exit;

  Split := TPaneSplit(FTree.Root);
  if (Split.Orientation <> FDesignChildrenOrientation)
     or (Split.ChildCount <> AContents.Count) then
    Exit;

  if not TryReadDesignChildSizes(AContents, FDesignChildrenOrientation, Sizes) then
    Exit;

  for I := 0 to High(Sizes) do
    if Sizes[I] <= 0 then
      Exit;

  Split.SetSizes(Sizes);
end;

procedure TnbDockingPaneHost.CollectDirectContents(
  AContents: TList<TnbDockingPaneContent>);
var
  I: Integer;
begin
  if AContents = nil then Exit;
  AContents.Clear;

  for I := 0 to ChildrenCount - 1 do
    if Children[I] is TnbDockingPaneContent then
      AContents.Add(TnbDockingPaneContent(Children[I]));
end;

procedure TnbDockingPaneHost.LayoutDirectChildren(
  AContents: TList<TnbDockingPaneContent>; AInteractiveSplitters: Boolean);
var
  I: Integer;
  Content: TnbDockingPaneContent;
  Splitter: TSplitter;
  Split: TPaneSplit;
  Info: TSplitterInfo;
  AvailableSize, ContentSize, Offset, SizeSum: Single;
  SplitterCount: Integer;
  Sizes: TArray<Single>;
begin
  FDesignSplitters.Clear;
  FSplitterInfos.Clear;
  FSplitterCovers.Clear;
  if AContents.Count = 0 then Exit;

  if FRootLayout <> nil then
    FRootLayout.Visible := False;

  BeginUpdate;
  try
    SizeSum := 0;
    if not TryReadRootSplitSizes(AContents, FDesignChildrenOrientation, Sizes) then
      TryReadDesignChildSizes(AContents, FDesignChildrenOrientation, Sizes);
    if Length(Sizes) = AContents.Count then
      for I := 0 to High(Sizes) do
        SizeSum := SizeSum + Sizes[I];
    SplitterCount := 0;
    if FTree.Root is TPaneSplit then
      for I := 0 to AContents.Count - 2 do
        if CanResizeBetween(TPaneSplit(FTree.Root), I) then
          Inc(SplitterCount);

    if FDesignChildrenOrientation = poVertical then
    begin
      AvailableSize := Height - Padding.Top - Padding.Bottom
        - (FSplitterSize * SplitterCount);
      if AvailableSize <= 0 then
        AvailableSize := 600;
      Offset := 0;

      for I := 0 to AContents.Count - 1 do
      begin
        Content := AContents[I];
        if SizeSum > 0 then
          ContentSize := AvailableSize * (Sizes[I] / SizeSum)
        else
          ContentSize := AvailableSize / AContents.Count;
        ContentSize := Max(ContentSize, Content.MinPaneHeight);
        Content.Align := TAlignLayout.Top;
        Content.Height := ContentSize;
        Content.Position.Y := Offset;
        if I = AContents.Count - 1 then
          Content.Align := TAlignLayout.Client;
        Offset := Offset + ContentSize;

        if (I < AContents.Count - 1)
           and (FTree.Root is TPaneSplit)
           and CanResizeBetween(TPaneSplit(FTree.Root), I) then
        begin
          Splitter := TSplitter.Create(nil);
          FDesignSplitters.Add(Splitter);
          Splitter.Stored := False;
          Splitter.ShowGrip := False;
          Splitter.Padding.Rect := RectF(0, 0, 0, 0);
          Splitter.Margins.Rect := RectF(0, 0, 0, 0);
          Splitter.Align := TAlignLayout.Top;
          Splitter.Height := FSplitterSize;
          Splitter.Position.Y := Offset;
          if AInteractiveSplitters then
          begin
            Splitter.MinSize := Max(AContents[I].MinPaneHeight,
              AContents[I + 1].MinPaneHeight);
            Splitter.OnMouseUp := HandleSplitterMouseUp;
            if FTree.Root is TPaneSplit then
            begin
              Split := TPaneSplit(FTree.Root);
              Info := TSplitterInfo.Create(Split, I);
              FSplitterInfos.Add(Info);
              Splitter.TagObject := Info;
            end;
            if (FSplitterColor shr 24) > 0 then
            begin
              var Cover := TRectangle.Create(Self);
              Cover.Parent := Splitter;
              Cover.Align := TAlignLayout.Contents;
              Cover.Fill.Color := FSplitterColor;
              Cover.Stroke.Kind := TBrushKind.None;
              Cover.HitTest := False;
              FSplitterCovers.Add(Cover);
            end
            else
              Splitter.Opacity := 0;
            InsertObject(Content.Index + 1, Splitter);
          end
          else
          begin
            Splitter.Parent := Self;
            Splitter.Locked := True;
            Splitter.HitTest := False;
          end;
          Offset := Offset + FSplitterSize;
        end;
      end;
    end
    else
    begin
      AvailableSize := Width - Padding.Left - Padding.Right
        - (FSplitterSize * SplitterCount);
      if AvailableSize <= 0 then
        AvailableSize := 800;
      Offset := 0;

      for I := 0 to AContents.Count - 1 do
      begin
        Content := AContents[I];
        if SizeSum > 0 then
          ContentSize := AvailableSize * (Sizes[I] / SizeSum)
        else
          ContentSize := AvailableSize / AContents.Count;
        ContentSize := Max(ContentSize, Content.MinPaneWidth);
        Content.Align := TAlignLayout.Left;
        Content.Width := ContentSize;
        Content.Position.X := Offset;
        if I = AContents.Count - 1 then
          Content.Align := TAlignLayout.Client;
        Offset := Offset + ContentSize;

        if (I < AContents.Count - 1)
           and (FTree.Root is TPaneSplit)
           and CanResizeBetween(TPaneSplit(FTree.Root), I) then
        begin
          Splitter := TSplitter.Create(nil);
          FDesignSplitters.Add(Splitter);
          Splitter.Stored := False;
          Splitter.ShowGrip := False;
          Splitter.Padding.Rect := RectF(0, 0, 0, 0);
          Splitter.Margins.Rect := RectF(0, 0, 0, 0);
          Splitter.Align := TAlignLayout.Left;
          Splitter.Width := FSplitterSize;
          Splitter.Position.X := Offset;
          if AInteractiveSplitters then
          begin
            Splitter.MinSize := Max(AContents[I].MinPaneWidth,
              AContents[I + 1].MinPaneWidth);
            Splitter.OnMouseUp := HandleSplitterMouseUp;
            if FTree.Root is TPaneSplit then
            begin
              Split := TPaneSplit(FTree.Root);
              Info := TSplitterInfo.Create(Split, I);
              FSplitterInfos.Add(Info);
              Splitter.TagObject := Info;
            end;
            if (FSplitterColor shr 24) > 0 then
            begin
              var Cover := TRectangle.Create(Self);
              Cover.Parent := Splitter;
              Cover.Align := TAlignLayout.Contents;
              Cover.Fill.Color := FSplitterColor;
              Cover.Stroke.Kind := TBrushKind.None;
              Cover.HitTest := False;
              FSplitterCovers.Add(Cover);
            end
            else
              Splitter.Opacity := 0;
            InsertObject(Content.Index + 1, Splitter);
          end
          else
          begin
            Splitter.Parent := Self;
            Splitter.Locked := True;
            Splitter.HitTest := False;
          end;
          Offset := Offset + FSplitterSize;
        end;
      end;
    end;

    if FBackgroundRect <> nil then
      FBackgroundRect.SendToBack;
    finally
    EndUpdate;
  end;
end;

procedure TnbDockingPaneHost.LayoutDesignChildren(
  AContents: TList<TnbDockingPaneContent>);
begin
  LayoutDirectChildren(AContents, False);
end;

procedure TnbDockingPaneHost.LayoutAlignedDesignChildren(
  AContents: TList<TnbDockingPaneContent>);
var
  I: Integer;
  Content: TnbDockingPaneContent;
begin
  FAlignedDesignChildrenReady := False;
  FDesignSplitters.Clear;
  FSplitterInfos.Clear;
  FSplitterCovers.Clear;

  if FRootLayout <> nil then
    FRootLayout.Visible := False;

  BeginUpdate;
  try
    for I := 0 to AContents.Count - 1 do
    begin
      Content := AContents[I];
      if Content.Align = TAlignLayout.None then
        Content.Align := TAlignLayout.Client;
      case Content.Align of
        TAlignLayout.Left, TAlignLayout.Right:
          if Content.Width < Content.MinPaneWidth then
            Content.Width := Content.MinPaneWidth;
        TAlignLayout.Top, TAlignLayout.Bottom:
          if Content.Height < Content.MinPaneHeight then
            Content.Height := Content.MinPaneHeight;
      end;
      Content.HeaderDragEnabled := not (csDesigning in ComponentState);
      Content.BringToFront;
      AddAlignedSplitterFor(Content);
    end;
    if FBackgroundRect <> nil then
      FBackgroundRect.SendToBack;
    FAlignedDesignChildrenReady := True;
  finally
    EndUpdate;
  end;
end;

procedure TnbDockingPaneHost.AddAlignedSplitterFor(AContent: TnbDockingPaneContent);
var
  Splitter: TSplitter;
  NeedsSplitter, InsertBeforeContent: Boolean;

  procedure AddCover;
  var
    Cover: TRectangle;
  begin
    if (FSplitterColor shr 24) = 0 then
    begin
      Splitter.Opacity := 0;
      Exit;
    end;

    Cover := TRectangle.Create(Self);
    Cover.Parent := Splitter;
    Cover.Align := TAlignLayout.Contents;
    Cover.Fill.Color := FSplitterColor;
    Cover.Stroke.Kind := TBrushKind.None;
    Cover.HitTest := False;
    FSplitterCovers.Add(Cover);
  end;

begin
  if AContent = nil then Exit;

  InsertBeforeContent := False;

  case AContent.Align of
    TAlignLayout.Left:
      NeedsSplitter := rsHorizontal in AContent.AllowResize;
    TAlignLayout.Right:
      begin
        NeedsSplitter := rsHorizontal in AContent.AllowResize;
        InsertBeforeContent := True;
      end;
    TAlignLayout.Top:
      NeedsSplitter := rsVertical in AContent.AllowResize;
    TAlignLayout.Bottom:
      begin
        NeedsSplitter := rsVertical in AContent.AllowResize;
        InsertBeforeContent := True;
      end;
  else
    NeedsSplitter := False;
  end;

  if not NeedsSplitter then Exit;

  Splitter := TSplitter.Create(nil);
  FDesignSplitters.Add(Splitter);
  Splitter.Stored := False;
  Splitter.ShowGrip := False;
  Splitter.Padding.Rect := RectF(0, 0, 0, 0);
  Splitter.Margins.Rect := RectF(0, 0, 0, 0);

  case AContent.Align of
    TAlignLayout.Left, TAlignLayout.Right:
      begin
        Splitter.Align := AContent.Align;
        Splitter.Width := FSplitterSize;
        Splitter.MinSize := AContent.MinPaneWidth;
      end;
    TAlignLayout.Top, TAlignLayout.Bottom:
      begin
        Splitter.Align := AContent.Align;
        Splitter.Height := FSplitterSize;
        Splitter.MinSize := AContent.MinPaneHeight;
      end;
  end;

  AddCover;

  if InsertBeforeContent then
    InsertObject(AContent.Index, Splitter)
  else
    InsertObject(AContent.Index + 1, Splitter);
end;

procedure TnbDockingPaneHost.LayoutLoadedSplitters(
  AContents: TList<TnbDockingPaneContent>);
begin
  LayoutDirectChildren(AContents, True);
end;

procedure TnbDockingPaneHost.HandleContentHeaderChanged(
  Sender: TnbDockingPaneContent);
var
  Leaf: TPaneLeaf;
begin
  (* Карточка сама перерисовалась — нам важно только обновить host
     и внешних подписчиков. *)
  Leaf := FindLeafByContent(Sender);
  if FAutoMatchBg then
  begin
    if (Leaf <> nil) and (Leaf = FActiveLeaf) then
      SyncBgFromContent(Sender);
  end;
  if FFocusMode and (Leaf <> nil) and not FBuilding then
    RefreshFocusSidebar;
  if (FTabs <> nil) then
    for var I := 0 to FTabs.Count - 1 do
      UpdateTabCaptionFromTree(FTabs[I]);
  RebuildTabButtons;
  if Assigned(FOnContentHeaderChanged) then
    FOnContentHeaderChanged(Self, Sender);
end;

procedure TnbDockingPaneHost.HandleContentSplitRequest(
  Sender: TnbDockingPaneContent; ADirection: TSplitDirection);
var
  Leaf: TPaneLeaf;
begin
  Leaf := FindLeafByContent(Sender);
  if Leaf = nil then Exit;
  if Leaf <> FActiveLeaf then InternalSetActive(Leaf);
  SplitActive(ADirection, nil);
end;

procedure TnbDockingPaneHost.HandleContentCloseRequest(
  Sender: TnbDockingPaneContent);
var
  Leaf: TPaneLeaf;
begin
  Leaf := FindLeafByContent(Sender);
  if Leaf = nil then Exit;
  if Leaf <> FActiveLeaf then InternalSetActive(Leaf);
  CloseActive;
end;

procedure TnbDockingPaneHost.HandleContentActivateRequest(
  Sender: TnbDockingPaneContent);
var
  Leaf: TPaneLeaf;
begin
  Leaf := FindLeafByContent(Sender);
  if Leaf <> nil then InternalSetActive(Leaf);
end;

procedure TnbDockingPaneHost.HandleContentHeaderDrag(
  ASender: TnbDockingPaneContent; APhase: TPaneHeaderDragPhase;
  const AScreenPt: TPointF);
var
  Leaf: TPaneLeaf;
begin
  Leaf := FindLeafByContent(ASender);
  if Leaf = nil then Exit;
  if not (csDesigning in ComponentState) then
  begin
    case APhase of
      phdStart: PaneHeaderDragBegin(Leaf);
      phdMove: PaneHeaderDragUpdate(AScreenPt);
      phdEnd: PaneHeaderDragEnd(AScreenPt);
    end;
  end;
  NotifyHeaderDrag(Leaf, APhase, AScreenPt);
end;

procedure TnbDockingPaneHost.PaneHeaderDragBegin(ALeaf: TPaneLeaf);
begin
  FDragSourceLeaf := ALeaf;
  FCurrentDropLeaf := nil;
  FCurrentDropHit := NoZone;
  FCurrentDropIsRoot := False;
  if FDropOverlay <> nil then
  begin
    FDropOverlay.Parent := Self;
    FDropOverlay.HideOverlay;
  end;
end;

procedure TnbDockingPaneHost.PaneHeaderDragUpdate(const AScreenPt: TPointF);
var
  LocalPt: TPointF;
  TargetLeaf: TPaneLeaf;
  Hit: TDropHitResult;
begin
  if (FDragSourceLeaf = nil) or (FDropOverlay = nil) then Exit;

  if IsPointOverTabBar(AScreenPt) then
  begin
    ClearDropOverlay;
    SetTabBarDropHighlight(True);
    Exit;
  end;
  SetTabBarDropHighlight(False);

  LocalPt := ScreenToLocal(AScreenPt);
  if TryShowRootDrop(LocalPt, Hit) then
  begin
    FCurrentDropLeaf := nil;
    FCurrentDropHit := Hit;
    FCurrentDropIsRoot := True;
    Exit;
  end;
  FCurrentDropIsRoot := False;

  TargetLeaf := FindLeafAt(LocalPt);
  if (TargetLeaf = nil) or (TargetLeaf = FDragSourceLeaf) then
  begin
    ClearDropOverlay;
    Exit;
  end;

  if TargetLeaf <> FCurrentDropLeaf then
  begin
    FCurrentDropLeaf := TargetLeaf;
    FDropOverlay.Parent := Self;
    FDropOverlay.ShowAt(LeafBounds(TargetLeaf));
  end;

  Hit := FDropOverlay.HitTestZone(LocalPt.X, LocalPt.Y);
  FCurrentDropHit := Hit;
  FDropOverlay.Highlight(Hit);
end;

procedure TnbDockingPaneHost.PaneHeaderDragEnd(const AScreenPt: TPointF);
var
  LocalPt: TPointF;
  TargetLeaf, SourceLeaf: TPaneLeaf;
  Hit: TDropHitResult;
  Content, TargetContent: TnbDockingPaneContent;
  DropOnTabBar: Boolean;
  DropOnRoot: Boolean;
begin
  SourceLeaf := FDragSourceLeaf;
  TargetLeaf := FCurrentDropLeaf;
  Hit := FCurrentDropHit;
  DropOnTabBar := IsPointOverTabBar(AScreenPt);
  DropOnRoot := FCurrentDropIsRoot;

  if (not DropOnTabBar) and (not Hit.HasZone) and (FDropOverlay <> nil) then
  begin
    LocalPt := ScreenToLocal(AScreenPt);
    TargetLeaf := FindLeafAt(LocalPt);
    if (TargetLeaf <> nil) and (TargetLeaf <> SourceLeaf) then
      Hit := FDropOverlay.HitTestZone(LocalPt.X, LocalPt.Y);
  end;

  ClearDropOverlay;
  FDragSourceLeaf := nil;

  if DropOnRoot and Hit.HasZone then
  begin
    if SourceLeaf = nil then Exit;
    Content := TakeLeafContent(SourceLeaf);
    if Content <> nil then
      SplitRoot(Hit.Direction, Content);
    Exit;
  end;

  if DropOnTabBar then
  begin
    if SourceLeaf = nil then Exit;
    if FTree.LeafCount <= 1 then Exit;
    Content := TakeLeafContent(SourceLeaf);
    if Content <> nil then
      AddTabWithContent(Content.Caption, Content);
    Exit;
  end;

  if (SourceLeaf = nil) or (TargetLeaf = nil) or (TargetLeaf = SourceLeaf)
     or (not Hit.HasZone) then
    Exit;

  TargetContent := TargetLeaf.Content;
  Content := TakeLeafContent(SourceLeaf);
  if Content = nil then Exit;
  TargetLeaf := FindLeafByContent(TargetContent);
  if TargetLeaf = nil then
  begin
    if FTree.Root = nil then
      SetInitialContent(Content)
    else
    begin
      InternalSetActive(FTree.FirstLeaf);
      SplitActive(Hit.Direction, Content);
    end;
    Exit;
  end;
  ActiveLeaf := TargetLeaf;
  SplitActive(Hit.Direction, Content);
end;

procedure TnbDockingPaneHost.ClearDropOverlay;
begin
  if FDropOverlay <> nil then
    FDropOverlay.HideOverlay;
  SetTabBarDropHighlight(False);
  FCurrentDropLeaf := nil;
  FCurrentDropHit := NoZone;
  FCurrentDropIsRoot := False;
end;

function TnbDockingPaneHost.IsPointOverTabBar(
  const AScreenPt: TPointF): Boolean;
var
  Pt: TPointF;
begin
  Result := False;
  if (not FVisibleTabs) or (FTabBar = nil) or (not FTabBar.Visible) then
    Exit;
  Pt := FTabBar.ScreenToLocal(AScreenPt);
  Result := (Pt.X >= 0) and (Pt.X <= FTabBar.Width)
    and (Pt.Y >= 0) and (Pt.Y <= FTabBar.Height);
end;

procedure TnbDockingPaneHost.SetTabBarDropHighlight(AValue: Boolean);
begin
  if FTabBar = nil then Exit;
  if AValue then
  begin
    FTabBar.Stroke.Kind := TBrushKind.Solid;
    FTabBar.Stroke.Color := FAccentColor;
    FTabBar.Stroke.Thickness := 2;
  end
  else
    FTabBar.Stroke.Kind := TBrushKind.None;
end;

function TnbDockingPaneHost.RootBounds: TRectF;
var
  Pt1, Pt2: TPointF;
begin
  Result := RectF(0, 0, 0, 0);
  if FRootLayout = nil then Exit;

  Pt1 := FRootLayout.LocalToAbsolute(PointF(0, 0));
  Pt2 := FRootLayout.LocalToAbsolute(PointF(FRootLayout.Width,
    FRootLayout.Height));
  Pt1 := Self.AbsoluteToLocal(Pt1);
  Pt2 := Self.AbsoluteToLocal(Pt2);
  Result := RectF(Pt1.X, Pt1.Y, Pt2.X, Pt2.Y);
end;

function TnbDockingPaneHost.TryShowRootDrop(const ALocalPt: TPointF;
  out AHit: TDropHitResult): Boolean;
var
  Bounds: TRectF;
  EdgeSize, LocalX, LocalY: Single;
begin
  Result := False;
  AHit := NoZone;
  if (FDropOverlay = nil) or (FTree = nil) or (FTree.Root = nil)
     or (FTree.LeafCount <= 1) then
    Exit;

  Bounds := RootBounds;
  if (Bounds.Width <= 0) or (Bounds.Height <= 0) then Exit;
  if (ALocalPt.X < Bounds.Left) or (ALocalPt.X > Bounds.Right)
     or (ALocalPt.Y < Bounds.Top) or (ALocalPt.Y > Bounds.Bottom) then
    Exit;

  EdgeSize := Min(PANE_ROOT_DROP_EDGE_SIZE,
    Min(Bounds.Width, Bounds.Height) / 3);
  LocalX := ALocalPt.X - Bounds.Left;
  LocalY := ALocalPt.Y - Bounds.Top;

  if LocalY <= EdgeSize then
    AHit := Zone(sdAbove)
  else if LocalY >= Bounds.Height - EdgeSize then
    AHit := Zone(sdBelow)
  else if LocalX <= EdgeSize then
    AHit := Zone(sdLeft)
  else if LocalX >= Bounds.Width - EdgeSize then
    AHit := Zone(sdRight)
  else
    Exit;

  FDropOverlay.Parent := Self;
  FDropOverlay.ShowAt(Bounds);
  FDropOverlay.Highlight(AHit);
  Result := True;
end;

function TnbDockingPaneHost.CreateDefaultContent: TnbDockingPaneContent;
begin
  Result := TnbDockingPaneContent.Create(Self);
  Result.Stored := False;
  Result.Caption := NextPaneCaption;
  Result.ShowCloseButton := True;
end;

function TnbDockingPaneHost.IsEmptyTab(ATab: TPaneHostTab): Boolean;
begin
  Result := (ATab = nil) or (ATab.Tree = nil) or (ATab.Tree.Root = nil);
end;

function TnbDockingPaneHost.NextPaneCaption: string;
var
  MaxNo, I: Integer;
  N: Integer;
  S: string;
begin
  MaxNo := 0;
  if FTabs <> nil then
    for I := 0 to FTabs.Count - 1 do
      if FTabs[I] <> nil then
      begin
        if FTabs[I].Tree <> nil then
          FTabs[I].Tree.EnumerateLeaves(
            procedure(ALeaf: TPaneLeaf)
            begin
              if (ALeaf = nil) or (ALeaf.Content = nil) then Exit;
              S := Trim(ALeaf.Content.Caption);
              if (Copy(S, 1, 5) = 'Pane ')
                 and TryStrToInt(Copy(S, 6, MaxInt), N)
                 and (N > MaxNo) then
                MaxNo := N;
            end);
      end;
  Result := 'Pane ' + (MaxNo + 1).ToString;
end;

function TnbDockingPaneHost.NextGroupCaption: string;
var
  MaxNo, I: Integer;
  CaptionNo: Integer;
  CaptionText: string;
begin
  MaxNo := 0;
  if FTabs <> nil then
    for I := 0 to FTabs.Count - 1 do
      if (FTabs[I] <> nil) and (not IsEmptyTab(FTabs[I])) then
      begin
        CaptionText := Trim(FTabs[I].Caption);
        if (Copy(CaptionText, 1, 6) = 'Group ')
           and TryStrToInt(Copy(CaptionText, 7, MaxInt), CaptionNo)
           and (CaptionNo > MaxNo) then
          MaxNo := CaptionNo;
      end;
  Result := 'Group ' + (MaxNo + 1).ToString;
end;

procedure TnbDockingPaneHost.EnsurePrimaryTab;
var
  Tab: TPaneHostTab;
begin
  if (FTabs <> nil) and (FTabs.Count > 0) then
    Exit;
  Tab := TPaneHostTab.Create('');
  Tab.Tree.OnChanged := HandleTreeChanged;
  FTabs.Add(Tab);
  FActiveTabIndex := 0;
  FTree := Tab.Tree;
end;

procedure TnbDockingPaneHost.SaveActiveTabState;
begin
  if (FTabs = nil) or (FActiveTabIndex < 0)
     or (FActiveTabIndex >= FTabs.Count) then
    Exit;
  FTabs[FActiveTabIndex].ActiveLeaf := FActiveLeaf;
end;

function TnbDockingPaneHost.TabCount: Integer;
begin
  Result := 0;
  if FTabs = nil then Exit;
  if (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then Exit;
  Result := FTabs.Count;
end;

function TnbDockingPaneHost.GetActiveTabIndex: Integer;
begin
  if (TabCount = 0) or (FActiveTabIndex < 0)
     or (FActiveTabIndex >= FTabs.Count) then
    Result := -1
  else
    Result := FActiveTabIndex;
end;

function TnbDockingPaneHost.AddTab(const ACaption: string): Integer;
var
  Tab: TPaneHostTab;
begin
  EnsurePrimaryTab;

  if (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then
  begin
    Tab := FTabs[0];
    Tab.Caption := ACaption;
    Tab.CustomCaption := ACaption <> '';
    Result := 0;
  end
  else
  begin
    Tab := TPaneHostTab.Create(ACaption);
    Tab.CustomCaption := ACaption <> '';
    Tab.Tree.OnChanged := HandleTreeChanged;
    Result := FTabs.Add(Tab);
  end;

  ActivateTabIndex(Result);
end;

function TnbDockingPaneHost.AddTabWithContent(const ACaption: string;
  AContent: TnbDockingPaneContent): Integer;
var
  Tab: TPaneHostTab;
  Leaf: TPaneLeaf;
begin
  Result := -1;
  if AContent = nil then Exit;

  if (FTabs <> nil) and (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then
  begin
    Tab := FTabs[0];
    Tab.Caption := ACaption;
    Tab.CustomCaption := False;
    Result := 0;
  end
  else
  begin
    Tab := TPaneHostTab.Create(ACaption);
    Result := FTabs.Add(Tab);
  end;

  AContent.Parent := nil;
  WireContent(AContent);
  Leaf := Tab.Tree.SetRootContent(AContent);
  Tab.ActiveLeaf := Leaf;
  Tab.Tree.OnChanged := HandleTreeChanged;
  UpdateTabCaptionFromTree(Tab);
  if Result = FActiveTabIndex then
  begin
    FTree := Tab.Tree;
    InternalSetActive(Leaf);
    RebuildVisualTree;
    RebuildTabButtons;
  end
  else
    ActivateTabIndex(Result);
end;

function TnbDockingPaneHost.AddTabWithTree(const ACaption: string;
  ANode: TPaneNode; AActiveLeaf: TPaneLeaf): Integer;
begin
  Result := AdoptTab(ACaption, ANode, AActiveLeaf);
end;

function TnbDockingPaneHost.AdoptTab(const ACaption: string;
  var ANode: TPaneNode; AActiveLeaf: TPaneLeaf): Integer;
var
  Tab: TPaneHostTab;
begin
  Result := -1;
  if ANode = nil then Exit;
  EnsurePrimaryTab;
  if (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then
    Result := 0
  else
    Result := FTabs.Add(TPaneHostTab.Create(ACaption));
  Tab := FTabs[Result];
  Tab.Caption := ACaption;
  // Install the root before exposing the new tab to activation callbacks.
  Tab.Tree.OnChanged := nil;
  try
    Tab.Tree.SetRootNode(ANode);
    ANode := nil;
  finally
    Tab.Tree.OnChanged := HandleTreeChanged;
  end;
  if AActiveLeaf = nil then AActiveLeaf := Tab.Tree.FirstLeaf;
  Tab.ActiveLeaf := AActiveLeaf;
  Tab.Tree.EnumerateLeaves(
    procedure(Leaf: TPaneLeaf)
    begin
      if Leaf.Content = nil then Exit;
      Leaf.Content.Parent := nil;
      WireContent(Leaf.Content);
    end);
  Tab.CustomCaption := (Tab.Tree.LeafCount > 1) and (ACaption <> '');
  if not Tab.CustomCaption then UpdateTabCaptionFromTree(Tab);
  if Result <> FActiveTabIndex then
    ActivateTabIndex(Result)
  else
  begin
    FTree := Tab.Tree;
    InternalSetActive(AActiveLeaf);
    RebuildVisualTree;
    RebuildTabButtons;
  end;
end;

function TnbDockingPaneHost.MoveTabTo(AIndex: Integer; ATarget: TnbDockingPaneHost;
  const ADropPoint: TPointF; AAsTab: Boolean): Boolean;
var
  Node: TPaneNode;
  Leaf: TPaneLeaf;
  Title: string;
begin
  Result := False;
  if (ATarget = nil) or (ATarget = Self) or (AIndex < 0) or
    (AIndex >= TabCount) then Exit;
  Node := nil;
  try
    ExtractTab(AIndex, Title, Leaf, Node);
    if Node = nil then Exit;
    if AAsTab then
      Result := ATarget.AdoptTab(Title, Node, Leaf) >= 0
    else
      Result := ATarget.AdoptAtPoint(ADropPoint, Node, Leaf);
  finally
    // Only an unclaimed root can be returned. A failed restore is never retried.
    if Node <> nil then AdoptTab(Title, Node, Leaf);
  end;
end;

function TnbDockingPaneHost.TakeTabTree(AIndex: Integer;
  out ACaption: string; out AActiveLeaf: TPaneLeaf): TPaneNode;
begin
  ExtractTab(AIndex, ACaption, AActiveLeaf, Result);
end;

procedure TnbDockingPaneHost.ExtractTab(AIndex: Integer;
  out ACaption: string; out AActiveLeaf: TPaneLeaf; out ANode: TPaneNode);
var
  Tab: TPaneHostTab;
  NewIndex: Integer;
begin
  ANode := nil;
  ACaption := '';
  AActiveLeaf := nil;
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;

  if AIndex = FActiveTabIndex then
    SaveActiveTabState;
  Tab := FTabs[AIndex];
  ACaption := Tab.Caption;
  AActiveLeaf := Tab.ActiveLeaf;
  Tab.Tree.EnumerateLeaves(
    procedure(ALeaf: TPaneLeaf)
    begin
      if (ALeaf <> nil) and (ALeaf.Content <> nil) then
      begin
        UnwireContent(ALeaf.Content);
        ALeaf.Content.Parent := nil;
      end;
    end);
  Tab.Tree.OnChanged := nil;
  ANode := Tab.Tree.ExtractRoot;

  if AIndex = FActiveTabIndex then
  begin
    FActiveLeaf := nil;
    FTree := nil;
    FActiveTabIndex := -1;
  end
  else if AIndex < FActiveTabIndex then
    Dec(FActiveTabIndex);
  FTabs.Delete(AIndex);
  if FTabs.Count = 0 then
    EnsurePrimaryTab;

  if FActiveTabIndex < 0 then
  begin
    if (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then
    begin
      FTree := FTabs[0].Tree;
      RebuildVisualTree;
      RebuildTabButtons;
    end
    else
    begin
      NewIndex := AIndex;
      if NewIndex >= FTabs.Count then
        NewIndex := FTabs.Count - 1;
      ActivateTabIndex(NewIndex);
    end;
  end
  else
    RebuildTabButtons;
end;

procedure TnbDockingPaneHost.UpdateExternalTabDrag(
  const AScreenPoint: TPointF);
var
  LocalPoint: TPointF;
  TargetLeaf: TPaneLeaf;
  Hit: TDropHitResult;
begin
  if IsPointOverTabBar(AScreenPoint) then
  begin
    ClearDropOverlay;
    SetTabBarDropHighlight(True);
    Exit;
  end;

  SetTabBarDropHighlight(False);
  LocalPoint := ScreenToLocal(AScreenPoint);
  if TryShowRootDrop(LocalPoint, Hit) then Exit;

  TargetLeaf := FindLeafAt(LocalPoint);
  if TargetLeaf = nil then
  begin
    ClearDropOverlay;
    Exit;
  end;

  FDropOverlay.Parent := Self;
  FDropOverlay.ShowAt(LeafBounds(TargetLeaf));
  Hit := FDropOverlay.HitTestZone(LocalPoint.X, LocalPoint.Y);
  FDropOverlay.Highlight(Hit);
end;

procedure TnbDockingPaneHost.CancelExternalTabDrag;
begin
  ClearDropOverlay;
end;

function TnbDockingPaneHost.TryTabDropAt(const AScreenPoint: TPointF;
  out AIndex: Integer): Boolean;
begin
  AIndex := -1;
  Result := IsPointOverTabBar(AScreenPoint);
  if not Result then Exit;
  if FAddButton.Visible and FAddButton.LocalRect.Contains(
    FAddButton.ScreenToLocal(AScreenPoint)) then Exit;
  // Empty tabs have no button, so the position in FTabButtons is not the tab index.
  for var Btn in FTabButtons do
    if Btn.Visible and Btn.LocalRect.Contains(Btn.ScreenToLocal(AScreenPoint)) then
    begin
      AIndex := Btn.Tag;
      Exit;
    end;
end;

function TnbDockingPaneHost.IsScreenPointOverTabBar(
  const AScreenPoint: TPointF): Boolean;
begin
  Result := IsPointOverTabBar(AScreenPoint);
end;

function TnbDockingPaneHost.DockTreeAtScreenPoint(
  const AScreenPoint: TPointF; ANode: TPaneNode;
  AActiveLeaf: TPaneLeaf): Boolean;

begin
  Result := AdoptAtPoint(AScreenPoint, ANode, AActiveLeaf);
end;

function TnbDockingPaneHost.AdoptAtPoint(const AScreenPoint: TPointF;
  var ANode: TPaneNode; AActiveLeaf: TPaneLeaf): Boolean;

  procedure WireNode(ACurrent: TPaneNode);
  var
    Split: TPaneSplit;
    I: Integer;
  begin
    if ACurrent = nil then Exit;
    if ACurrent is TPaneLeaf then
    begin
      if TPaneLeaf(ACurrent).Content <> nil then
      begin
        TPaneLeaf(ACurrent).Content.Parent := nil;
        WireContent(TPaneLeaf(ACurrent).Content);
      end;
      Exit;
    end;

    Split := ACurrent.AsSplit;
    if Split = nil then Exit;
    for I := 0 to Split.ChildCount - 1 do
      WireNode(Split.Children[I]);
  end;

var
  Changed: TPaneTreeChangeEvent;
  LocalPoint: TPointF;
  TargetLeaf: TPaneLeaf;
  Hit: TDropHitResult;
  TargetIsRoot: Boolean;
begin
  Result := False;
  if (ANode = nil) or (FTree = nil) or (FTree.Root = nil) then Exit;

  LocalPoint := ScreenToLocal(AScreenPoint);
  TargetIsRoot := TryShowRootDrop(LocalPoint, Hit);
  TargetLeaf := nil;
  if not TargetIsRoot then
  begin
    TargetLeaf := FindLeafAt(LocalPoint);
    if TargetLeaf = nil then
    begin
      ClearDropOverlay;
      Exit;
    end;
    FDropOverlay.Parent := Self;
    FDropOverlay.ShowAt(LeafBounds(TargetLeaf));
    Hit := FDropOverlay.HitTestZone(LocalPoint.X, LocalPoint.Y);
    FDropOverlay.Highlight(Hit);
  end;
  ClearDropOverlay;
  if not Hit.HasZone then Exit;

  WireNode(ANode);
  Changed := FTree.OnChanged;
  FTree.OnChanged := nil;
  try
    if TargetIsRoot then
      FTree.SplitRootWithNode(Hit.Direction, ANode)
    else
      FTree.SplitLeafWithNode(TargetLeaf, Hit.Direction, ANode);
    ANode := nil;
  finally
    FTree.OnChanged := Changed;
  end;
  if Assigned(Changed) then
  begin
    FBuilding := True;
    try
      Changed(FTree);
    finally
      FBuilding := False;
    end;
  end;

  if AActiveLeaf = nil then
    AActiveLeaf := FTree.FirstLeaf;
  InternalSetActive(AActiveLeaf);
  if (FTabs <> nil) and (FActiveTabIndex >= 0)
     and (FActiveTabIndex < FTabs.Count) then
    UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
  RebuildVisualTree;
  RebuildTabButtons;
  Result := True;
end;

procedure TnbDockingPaneHost.ActivateTab(AIndex: Integer);
begin
  ActivateTabIndex(AIndex);
end;

// OnTabClosed is a pre-removal notification. A listener may synchronously
// close a peer, switch tabs or destroy this host. Only the retained state is
// safe to inspect until it resolves the original tab again.
function TnbDockingPaneHost.PrepareClose(var AIndex: Integer;
  ALeaf: TPaneLeaf): Boolean;
var
  State: IDeferredTabClose;
  Identity: IInterface;
  Content: TnbDockingPaneContent;

  function Resolve: Boolean;
  begin
    AIndex := State.IndexOf(Identity);
    Result := AIndex >= 0;
    if Result and (ALeaf <> nil) then
      Result := (FActiveTabIndex = AIndex) and (FTree <> nil) and
        (FActiveLeaf = ALeaf) and (FActiveLeaf.Content = Content);
  end;

begin
  Result := False;
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) or
    FTabs[AIndex].FClosing then Exit;
  if FDeferredTabClose = nil then
    FDeferredTabClose := TDeferredTabClose.Create(Self);
  State := FDeferredTabClose as IDeferredTabClose;
  Identity := FTabs[AIndex].FCloseIdentity;
  FTabs[AIndex].FClosing := True;
  try
    Content := nil;
    if ALeaf <> nil then
    begin
      Content := ALeaf.Content;
      if (Content <> nil) and not Content.CanClose then Exit;
      if not Resolve then Exit;
    end;
    if Assigned(FOnTabClosed) and ((ALeaf = nil) or (FTree.LeafCount <= 1)) then
      FOnTabClosed(Self, AIndex);
    Result := Resolve;
  finally
    AIndex := State.IndexOf(Identity);
    if AIndex >= 0 then FTabs[AIndex].FClosing := False;
  end;
end;

procedure TnbDockingPaneHost.CloseTab(AIndex: Integer);
var
  Tab: TPaneHostTab;
  Contents: TList<TnbDockingPaneContent>;
  NewIndex, ClosedIndex: Integer;
  Content: TnbDockingPaneContent;

  procedure ReleaseContent(AContent: TnbDockingPaneContent);
  begin
    if AContent = nil then Exit;
    AContent.Deactivate;
    AContent.SetActive(False);
    UnwireContent(AContent);
    // FMX tracks early owner destruction and removes the object from its pool.
    // A queued closure with a raw pointer would free it a second time.
    AContent.Release;
  end;
begin
  if not PrepareClose(AIndex, nil) then Exit;
  ClosedIndex := AIndex;
  Tab := FTabs[AIndex];
  Contents := TList<TnbDockingPaneContent>.Create;
  try
    if (Tab <> nil) and (Tab.Tree <> nil) then
      Tab.Tree.EnumerateLeaves(
        procedure(ALeaf: TPaneLeaf)
        begin
          if (ALeaf <> nil) and (ALeaf.Content <> nil) then
            Contents.Add(ALeaf.Content);
        end);
    for Content in Contents do
      ReleaseContent(Content);
  finally
    Contents.Free;
  end;

  if AIndex = FActiveTabIndex then
  begin
    FActiveLeaf := nil;
    FTree := nil;
    FActiveTabIndex := -1;
  end
  else if AIndex < FActiveTabIndex then
    Dec(FActiveTabIndex);

  FTabs.Delete(AIndex);

  if FTabs.Count = 0 then
    EnsurePrimaryTab;

  if FActiveTabIndex < 0 then
  begin
    if (FTabs.Count = 1) and IsEmptyTab(FTabs[0]) then
    begin
      FTree := FTabs[0].Tree;
      RebuildVisualTree;
      RebuildTabButtons;
    end
    else
    begin
      NewIndex := ClosedIndex;
      if NewIndex >= FTabs.Count then
        NewIndex := FTabs.Count - 1;
      ActivateTabIndex(NewIndex);
    end;
  end
  else
    RebuildTabButtons;
end;

function TnbDockingPaneHost.TabCaption(AIndex: Integer): string;
begin
  Result := '';
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;
  Result := FTabs[AIndex].Caption;
end;

function TnbDockingPaneHost.TabTree(AIndex: Integer): TPaneTree;
begin
  Result := nil;
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;
  Result := FTabs[AIndex].Tree;
end;

function TnbDockingPaneHost.TabActiveLeaf(AIndex: Integer): TPaneLeaf;
begin
  Result := nil;
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;
  Result := FTabs[AIndex].ActiveLeaf;
  if (Result = nil) and (FTabs[AIndex].Tree <> nil) then
    Result := FTabs[AIndex].Tree.FirstLeaf;
end;

function TnbDockingPaneHost.TabActiveContent(
  AIndex: Integer): TnbDockingPaneContent;
var
  Leaf: TPaneLeaf;
begin
  Result := nil;
  Leaf := TabActiveLeaf(AIndex);
  if Leaf <> nil then
    Result := Leaf.Content;
end;

function TnbDockingPaneHost.CaptionForTab(ATab: TPaneHostTab;
  const AFallback: string): string;
begin
  Result := AFallback;
  if (ATab <> nil) and (ATab.Caption <> '') then
    Result := ATab.Caption;
end;

function TnbDockingPaneHost.CountGroupPanes(ATree: TPaneTree): Integer;
var
  Count: Integer;
begin
  Count := 0;
  if ATree <> nil then
    ATree.EnumerateLeaves(
      procedure(ALeaf: TPaneLeaf)
      begin
        if (ALeaf.Content <> nil) and ALeaf.Content.IncludeInGroupCount then
          Inc(Count);
      end);
  Result := Count;
end;

function TnbDockingPaneHost.FirstGroupPaneLeaf(ATree: TPaneTree): TPaneLeaf;
var
  Found: TPaneLeaf;
begin
  Found := nil;
  if ATree <> nil then
    ATree.EnumerateLeaves(
      procedure(ALeaf: TPaneLeaf)
      begin
        if (Found = nil) and (ALeaf.Content <> nil)
           and ALeaf.Content.IncludeInGroupCount then
          Found := ALeaf;
      end);
  Result := Found;
end;

procedure TnbDockingPaneHost.UpdateTabCaptionFromTree(ATab: TPaneHostTab);
var
  Leaf: TPaneLeaf;
  CaptionText: string;
  GroupNo, PaneCount: Integer;
begin
  if (ATab = nil) or (ATab.Tree = nil) then Exit;
  PaneCount := CountGroupPanes(ATab.Tree);

  if PaneCount = 1 then
  begin
    ATab.CustomCaption := False;
    Leaf := FirstGroupPaneLeaf(ATab.Tree);
    if (Leaf <> nil) and (Leaf.Content <> nil) then
      ATab.Caption := Leaf.Content.Caption
    else
      ATab.Caption := '';
    Exit;
  end;

  if PaneCount > 1 then
  begin
    if ATab.CustomCaption and (ATab.Caption <> '') then Exit;

    CaptionText := Trim(ATab.Caption);
    if not ((Copy(CaptionText, 1, 6) = 'Group ')
       and TryStrToInt(Copy(CaptionText, 7, MaxInt), GroupNo)) then
      ATab.Caption := NextGroupCaption;
    Exit;
  end;

  ATab.Caption := '';
  ATab.CustomCaption := False;
end;

procedure TnbDockingPaneHost.SetLeafLogicalSize(ALeaf: TPaneLeaf;
  ASize: Single);
var
  ParentSplit: TPaneSplit;
  Bounds: TRectF;
  CurrentShare, ParentExtent, DesiredShare, RemainingShare, Scale: Single;
  Sizes: TArray<Single>;
  I, LeafIndex: Integer;
begin
  if (ALeaf = nil) or (ALeaf.Parent = nil) or (ASize <= 0) then Exit;
  ParentSplit := ALeaf.Parent;
  LeafIndex := ParentSplit.IndexOfChild(ALeaf);
  if LeafIndex < 0 then Exit;

  CurrentShare := ParentSplit.GetSize(LeafIndex);
  if CurrentShare <= 0 then Exit;
  Bounds := LeafBounds(ALeaf);
  if ParentSplit.Orientation = poHorizontal then
    ParentExtent := Bounds.Width / CurrentShare
  else
    ParentExtent := Bounds.Height / CurrentShare;
  if ParentExtent <= 0 then Exit;

  DesiredShare := EnsureRange(ASize / ParentExtent, 0.05, 0.45);
  RemainingShare := 1 - CurrentShare;
  if RemainingShare <= 0 then Exit;
  Scale := (1 - DesiredShare) / RemainingShare;
  SetLength(Sizes, ParentSplit.ChildCount);
  for I := 0 to ParentSplit.ChildCount - 1 do
    if I = LeafIndex then
      Sizes[I] := DesiredShare
    else
      Sizes[I] := ParentSplit.GetSize(I) * Scale;
  ParentSplit.SetSizes(Sizes);
  RebuildVisualTree;
end;

procedure TnbDockingPaneHost.ActivateTabIndex(AIndex: Integer);
var
  OldLeaf, NewLeaf: TPaneLeaf;
  OldIndex: Integer;
begin
  EnsurePrimaryTab;
  if (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;
  if AIndex = FActiveTabIndex then Exit;

  OldIndex := FActiveTabIndex;
  OldLeaf := FActiveLeaf;
  if (OldLeaf <> nil) and (OldLeaf.Content <> nil) then
  begin
    OldLeaf.Content.Deactivate;
    OldLeaf.Content.SetActive(False);
  end;

  SaveActiveTabState;
  FActiveTabIndex := AIndex;
  FTree := FTabs[AIndex].Tree;
  FTree.OnChanged := HandleTreeChanged;
  FActiveLeaf := nil;
  NewLeaf := FTabs[AIndex].ActiveLeaf;
  if NewLeaf = nil then
    NewLeaf := FTree.FirstLeaf;
  InternalSetActive(NewLeaf);
  ValidateFocusMode;
  RebuildVisualTree;
  if (FTabButtons <> nil) and (FTabButtons.Count = FTabs.Count) then
    UpdateTabButtonStates
  else
    RebuildTabButtons;

  if Assigned(FOnActiveTabChanged) then
    FOnActiveTabChanged(Self, OldIndex, FActiveTabIndex);
end;

procedure TnbDockingPaneHost.RemoveActiveTabIfEmpty;
var
  NewIndex: Integer;
begin
  if (FTabs = nil) or (FActiveTabIndex < 0)
     or (FActiveTabIndex >= FTabs.Count) or (FTree = nil)
     or (FTree.Root <> nil) then
    Exit;

  if FTabs.Count <= 1 then
  begin
    FTabs[0].Caption := '';
    FTabs[0].CustomCaption := False;
    FTabs[0].ActiveLeaf := nil;
    FActiveLeaf := nil;
    RebuildVisualTree;
    RebuildTabButtons;
    Exit;
  end;

  NewIndex := FActiveTabIndex;
  FTabs.Delete(FActiveTabIndex);
  if NewIndex >= FTabs.Count then
    NewIndex := FTabs.Count - 1;

  FActiveTabIndex := -1;
  FActiveLeaf := nil;
  FTree := nil;
  ActivateTabIndex(NewIndex);
end;

procedure TnbDockingPaneHost.HandleTabButtonMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  TabIndex: Integer;
  ScreenPoint: TPointF;
begin
  if not (Sender is TControl) then Exit;
  TabIndex := TControl(Sender).Tag;
  if Button = TMouseButton.mbRight then
  begin
    ActivateTabIndex(TabIndex);
    ScreenPoint := TControl(Sender).LocalToScreen(PointF(X, Y));
    if Assigned(FOnTabContext) then
      FOnTabContext(Self, TabIndex, ScreenPoint);
    Exit;
  end;
  if Button <> TMouseButton.mbLeft then Exit;

  FTabDragIndex := TControl(Sender).Tag;
  FTabDragStartX := X;
  FTabDragStartY := Y;
  FTabDragActive := False;
  FTabDragTargetLeaf := nil;
  FTabDragHit := NoZone;
  FTabDragTargetIsRoot := False;
  TControlAccess(Sender).Capture;
end;

procedure TnbDockingPaneHost.HandleTabButtonMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Single);
var
  ScreenPt: TPointF;
begin
  if (FTabDragIndex < 0) or (FTabDragIndex >= FTabs.Count) then Exit;
  if not (Sender is TControl) then Exit;

  if (not FTabDragActive)
     and ((Abs(X - FTabDragStartX) > PANE_TAB_DRAG_THRESHOLD)
          or (Abs(Y - FTabDragStartY) > PANE_TAB_DRAG_THRESHOLD)) then
  begin
    FTabDragActive := True;
    {$IFDEF MACOS}
    // FMX may stop routing the drag to this form at the window boundary.
    if FTabDragTimer = nil then
    begin
      FTabDragTimer := TTimer.Create(Self);
      FTabDragTimer.Enabled := False;
      FTabDragTimer.Interval := 32;
      FTabDragTimer.OnTimer := CheckTabDragRelease;
    end;
    FTabDragIdentity := FTabs[FTabDragIndex].FCloseIdentity;
    FTabDragTimer.Enabled := True;
    {$ENDIF}
  end;

  if FTabDragActive then
  begin
    ScreenPt := TControl(Sender).LocalToScreen(PointF(X, Y));
    {$IFDEF MACOS}
    FTabDragLastPoint := ScreenPt;
    {$ENDIF}
    UpdateTabDrag(ScreenPt);
    if Assigned(FOnTabDragMove) then
      FOnTabDragMove(Self, FTabDragIndex, ScreenPt);
  end;
end;

{$IFDEF MACOS}
procedure TnbDockingPaneHost.CheckTabDragRelease(Sender: TObject);
var
  Mouse: IFMXMouseService;
  Btn: TControlAccess;
  P: TPointF;
begin
  if not FTabDragActive or (FTabDragIndex < 0) or
     (FTabDragIndex >= FTabButtons.Count) or (FTabDragIndex >= FTabs.Count) or
     (FTabs[FTabDragIndex].FCloseIdentity <> FTabDragIdentity) or
     not TPlatformServices.Current.SupportsPlatformService(IFMXMouseService, Mouse) then
  begin
    CancelTabDrag;
    Exit;
  end;
  Btn := TControlAccess(FTabButtons[FTabDragIndex]);
  P := Mouse.GetMousePos;
  if (TNSEvent.OCClass.pressedMouseButtons and 1) <> 0 then
  begin
    if P = FTabDragLastPoint then Exit;
    P := Btn.ScreenToLocal(P);
    HandleTabButtonMouseMove(Btn, [ssLeft], P.X, P.Y);
    Exit;
  end;
  P := Btn.ScreenToLocal(P);
  Btn.Pressed := False;
  HandleTabButtonMouseUp(Btn, TMouseButton.mbLeft, [], P.X, P.Y);
end;
{$ENDIF}

procedure TnbDockingPaneHost.HandleTabButtonMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  TabIndex: Integer;
  WasDragging: Boolean;
  ScreenPt: TPointF;
  Handled: Boolean;
begin
  if Button <> TMouseButton.mbLeft then Exit;
  if not (Sender is TControl) then Exit;

  if FTabDragIndex < 0 then Exit;
  {$IFDEF MACOS}
  if FTabDragTimer <> nil then FTabDragTimer.Enabled := False;
  {$ENDIF}
  TControlAccess(Sender).ReleaseCapture;
  TabIndex := FTabDragIndex;
  WasDragging := FTabDragActive;
  ScreenPt := TControl(Sender).LocalToScreen(PointF(X, Y));

  if WasDragging then
  begin
    Handled := False;
    try
      if Assigned(FOnTabDragEnd) then
        FOnTabDragEnd(Self, TabIndex, ScreenPt, Handled);
      if not Handled then
      begin
        UpdateTabDrag(ScreenPt);
        FinishTabDrag(ScreenPt);
      end;
    finally
      if FTabDragIndex >= 0 then CancelTabDrag;
    end;
  end
  else
  begin
    CancelTabDrag;
    if Assigned(FOnTabInvoked) then
      FOnTabInvoked(Self, TabIndex);
    ActivateTabIndex(TabIndex);
  end;
end;

procedure TnbDockingPaneHost.HandleTabButtonDblClick(Sender: TObject);
var
  TabIndex: Integer;
  Tab: TPaneHostTab;
  NewCaption: string;
  Values: array[0..0] of string;
  Leaf: TPaneLeaf;
begin
  if not (Sender is TControl) then Exit;
  TabIndex := TControl(Sender).Tag;
  if (FTabs = nil) or (TabIndex < 0) or (TabIndex >= FTabs.Count) then Exit;

  CancelTabDrag;
  Tab := FTabs[TabIndex];
  NewCaption := CaptionForTab(Tab, Tab.Caption);
  Values[0] := NewCaption;
  if not TDialogServiceSync.InputQuery('Rename tab', ['Caption'], Values) then Exit;
  NewCaption := Values[0];
  NewCaption := Trim(NewCaption);
  if NewCaption = '' then Exit;

  if (Tab.Tree <> nil) and (Tab.Tree.LeafCount > 1) then
  begin
    Tab.Caption := NewCaption;
    Tab.CustomCaption := True;
  end
  else if (Tab.Tree <> nil) and (Tab.Tree.LeafCount = 1) then
  begin
    Leaf := Tab.Tree.FirstLeaf;
    if (Leaf <> nil) and (Leaf.Content <> nil) then
      Leaf.Content.Caption := NewCaption;
    Tab.CustomCaption := False;
    UpdateTabCaptionFromTree(Tab);
  end
  else
    Tab.Caption := NewCaption;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.HandleTabButtonMouseEnter(Sender: TObject);
var
  TabIndex: Integer;
begin
  if not (Sender is TRectangle) then Exit;
  TabIndex := TRectangle(Sender).Tag;
  if TabIndex = FActiveTabIndex then Exit;
  TRectangle(Sender).Fill.Color := FTabHoverColor;
end;

procedure TnbDockingPaneHost.HandleTabButtonMouseLeave(Sender: TObject);
begin
  UpdateTabButtonStates;
end;

procedure TnbDockingPaneHost.HandleTabCloseButtonMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  TabIndex: Integer;
  State: IDeferredTabClose;
  Identity: IInterface;
begin
  if (Button <> TMouseButton.mbLeft) or (csDestroying in ComponentState) then Exit;
  if not (Sender is TControl) then Exit;
  // A released button can outlive the tab-bar rebuild that detached it.
  // Never reinterpret its old Tag as the index of a replacement tab.
  if not (TControl(Sender).Parent is TRectangle) or
     (TControl(Sender).Parent.Parent <> FTabBar) or
     (FTabButtons.IndexOf(TRectangle(TControl(Sender).Parent)) < 0) then Exit;
  TabIndex := TControl(Sender).Tag;
  if (FTabs = nil) or (TabIndex < 0) or (TabIndex >= FTabs.Count) then Exit;
  if FDeferredTabClose = nil then
    FDeferredTabClose := TDeferredTabClose.Create(Self);
  State := FDeferredTabClose as IDeferredTabClose;
  Identity := FTabs[TabIndex].FCloseIdentity;
  State.Request(Identity);
end;

procedure TnbDockingPaneHost.HandleTabCloseButtonMouseEnter(Sender: TObject);
begin
  if not (Sender is TRectangle) then Exit;
  TRectangle(Sender).Fill.Kind := TBrushKind.Solid;
  TRectangle(Sender).Fill.Color := BlendAlphaColor(FTabHoverColor,
    FTabBarColor, 0.30);
end;

procedure TnbDockingPaneHost.HandleTabCloseButtonMouseLeave(Sender: TObject);
begin
  if not (Sender is TRectangle) then Exit;
  TRectangle(Sender).Fill.Kind := TBrushKind.None;
end;

procedure TnbDockingPaneHost.UpdateTabDrag(const AScreenPt: TPointF);
var
  LocalPt: TPointF;
  TargetLeaf: TPaneLeaf;
  Hit: TDropHitResult;
begin
  if (FTabDragIndex < 0) or (FTabDragIndex >= FTabs.Count)
     or (FDropOverlay = nil) then
    Exit;
  if FTabDragIndex = FActiveTabIndex then
  begin
    ClearDropOverlay;
    Exit;
  end;
  if FTabs[FTabDragIndex].Tree.LeafCount <> 1 then
  begin
    ClearDropOverlay;
    Exit;
  end;

  LocalPt := ScreenToLocal(AScreenPt);
  if TryShowRootDrop(LocalPt, Hit) then
  begin
    FTabDragTargetLeaf := nil;
    FTabDragHit := Hit;
    FTabDragTargetIsRoot := True;
    Exit;
  end;
  FTabDragTargetIsRoot := False;

  TargetLeaf := FindLeafAt(LocalPt);
  if TargetLeaf = nil then
  begin
    ClearDropOverlay;
    FTabDragTargetLeaf := nil;
    FTabDragHit := NoZone;
    Exit;
  end;

  if TargetLeaf <> FTabDragTargetLeaf then
  begin
    FTabDragTargetLeaf := TargetLeaf;
    FDropOverlay.Parent := Self;
    FDropOverlay.ShowAt(LeafBounds(TargetLeaf));
  end;

  Hit := FDropOverlay.HitTestZone(LocalPt.X, LocalPt.Y);
  FTabDragHit := Hit;
  FDropOverlay.Highlight(Hit);
end;

procedure TnbDockingPaneHost.FinishTabDrag(const AScreenPt: TPointF);
var
  SourceTab: TPaneHostTab;
  SourceLeaf, TargetLeaf: TPaneLeaf;
  Content, TargetContent: TnbDockingPaneContent;
  Hit: TDropHitResult;
  SourceIndex: Integer;
  TargetIsRoot: Boolean;
begin
  SourceIndex := FTabDragIndex;
  TargetLeaf := FTabDragTargetLeaf;
  Hit := FTabDragHit;
  TargetIsRoot := FTabDragTargetIsRoot;
  CancelTabDrag;

  if (SourceIndex < 0) or (SourceIndex >= FTabs.Count)
     or (SourceIndex = FActiveTabIndex) or (not Hit.HasZone)
     or ((TargetLeaf = nil) and (not TargetIsRoot)) then
    Exit;

  SourceTab := FTabs[SourceIndex];
  if SourceTab.Tree.LeafCount <> 1 then Exit;
  SourceLeaf := SourceTab.Tree.FirstLeaf;
  if (SourceLeaf = nil) or (SourceLeaf.Content = nil) then Exit;

  Content := SourceLeaf.Content;
  Content.Parent := nil;
  SourceTab.Tree.Clear;

  FTabs.Delete(SourceIndex);
  if SourceIndex < FActiveTabIndex then
    Dec(FActiveTabIndex);
  FTree := FTabs[FActiveTabIndex].Tree;
  if TargetIsRoot then
  begin
    SplitRoot(Hit.Direction, Content);
    if ActiveLeafContent = Content then Content.FocusAfterDock;
    Exit;
  end;

  TargetContent := TargetLeaf.Content;
  TargetLeaf := FindLeafByContent(TargetContent);
  if TargetLeaf = nil then
  begin
    AddTabWithContent(Content.Caption, Content);
    Exit;
  end;

  // The drop target may differ from the active pane. Keep the latter
  // until InternalSetActive deactivates it and selects the new leaf.
  SplitAt(TargetLeaf, Hit.Direction, Content);
  if ActiveLeafContent = Content then Content.FocusAfterDock;
end;

procedure TnbDockingPaneHost.CancelTabDrag;
begin
  {$IFDEF MACOS}
  if FTabDragTimer <> nil then FTabDragTimer.Enabled := False;
  FTabDragIdentity := nil;
  {$ENDIF}
  ClearDropOverlay;
  FTabDragIndex := -1;
  FTabDragActive := False;
  FTabDragTargetLeaf := nil;
  FTabDragHit := NoZone;
  FTabDragTargetIsRoot := False;
end;

procedure TnbDockingPaneHost.RefreshTabLayout;
begin
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetTabBarHost(AHost: TControl);
begin
  if FTabBarHost = AHost then
  begin
    LayoutTabBarChildren;
    Exit;
  end;

  if FTabBarHost <> nil then
    FTabBarHost.RemoveFreeNotification(Self);
  FTabBarHost := AHost;
  if FTabBarHost <> nil then
    FTabBarHost.FreeNotification(Self);

  if FTabBar <> nil then
  begin
    if FTabBarHost <> nil then
      FTabBar.Parent := FTabBarHost
    else
      FTabBar.Parent := Self;
    UpdateTabBarChrome;
  end;
end;

procedure TnbDockingPaneHost.UpdateTabButtonStates;
var
  I: Integer;
  Btn: TRectangle;
begin
  if FTabButtons = nil then Exit;
  for I := 0 to FTabButtons.Count - 1 do
  begin
    Btn := FTabButtons[I];
    if Btn = nil then Continue;
    if I = FActiveTabIndex then
      Btn.Fill.Color := FTabActiveColor
    else
      Btn.Fill.Color := FTabInactiveColor;
  end;
end;

procedure TnbDockingPaneHost.LayoutTabButtons;
var
  I, VisibleCount: Integer;
  Btn: TRectangle;
  Pos, BarSize, AvailableWidth, TotalWidth, WidthScale: Single;
  NaturalWidth, TargetWidth: Single;
begin
  if (FTabBar = nil) or (FTabButtons = nil) then Exit;
  if not FVisibleTabs then Exit;

  BarSize := FTabBarSize;
  Pos := PANE_TAB_MARGIN;

  if not (FTabPosition in [dtpLeft, dtpRight]) then
  begin
    VisibleCount := 0;
    TotalWidth := 0;
    for I := 0 to FTabButtons.Count - 1 do
    begin
      Btn := FTabButtons[I];
      if Btn = nil then Continue;
      if Btn.TagFloat > 0 then
        NaturalWidth := Btn.TagFloat
      else
        NaturalWidth := Btn.Width;
      Inc(VisibleCount);
      TotalWidth := TotalWidth + NaturalWidth;
    end;

    if VisibleCount > 0 then
    begin
      TotalWidth := TotalWidth + PANE_TAB_SPACING * Max(0, VisibleCount - 1);
      AvailableWidth := Max(0, FTabBar.Width - PANE_TAB_MARGIN * 2);
      if FShowAddButton then
        AvailableWidth := Max(0, AvailableWidth -
          (PANE_TAB_ADD_BUTTON_WIDTH - 10) - PANE_TAB_SPACING);
      WidthScale := 1;
      if TotalWidth > AvailableWidth then
        WidthScale := Max(0, AvailableWidth -
          PANE_TAB_SPACING * Max(0, VisibleCount - 1)) /
          Max(1, TotalWidth - PANE_TAB_SPACING * Max(0, VisibleCount - 1));

      for I := 0 to FTabButtons.Count - 1 do
      begin
        Btn := FTabButtons[I];
        if Btn = nil then Continue;
        if Btn.TagFloat > 0 then
          NaturalWidth := Btn.TagFloat
        else
          NaturalWidth := Btn.Width;
        TargetWidth := NaturalWidth * WidthScale;
        if not SameValue(Btn.Width, TargetWidth, 0.5) then
          Btn.Width := TargetWidth;
        if (Btn.ChildrenCount > 1) and
           (Btn.Children[1] is TRectangle) then
          TRectangle(Btn.Children[1]).Position.X := Max(0,
            TargetWidth - PANE_TAB_CLOSE_SIZE - 4);
      end;
    end;
  end;

  for I := 0 to FTabButtons.Count - 1 do
  begin
    Btn := FTabButtons[I];
    if Btn = nil then Continue;

    if FTabPosition in [dtpLeft, dtpRight] then
    begin
      Btn.Position.X := PANE_TAB_CROSS_MARGIN;
      Btn.Position.Y := Pos;
      Pos := Pos + Btn.Height + PANE_TAB_SPACING;
    end
    else
    begin
      Btn.Position.X := Pos;
      Btn.Position.Y := PANE_TAB_CROSS_MARGIN;
      Btn.Height := BarSize - PANE_TAB_CROSS_MARGIN * 2;
      Pos := Pos + Btn.Width + PANE_TAB_SPACING;
    end;
  end;
end;

procedure TnbDockingPaneHost.LayoutTabBarChildren;
var
  BarSize, BtnSize, AfterTabs: Single;
  I: Integer;
begin
  if FTabBar = nil then Exit;

  LayoutTabButtons;

  if FAddButton <> nil then
  begin
    BarSize := FTabBarSize;
    BtnSize := PANE_TAB_ADD_BUTTON_WIDTH - 10;
    FAddButton.Visible := FVisibleTabs and FShowAddButton;
    FAddButton.Width := BtnSize;
    FAddButton.Height := BtnSize;
    if FTabPosition in [dtpLeft, dtpRight] then
    begin
      FAddButton.Position.X := (BarSize - BtnSize) / 2;
      FAddButton.Position.Y := FTabBar.Height - BtnSize - PANE_TAB_MARGIN;
    end
    else
    begin
      AfterTabs := PANE_TAB_MARGIN;
      for I := 0 to FTabButtons.Count - 1 do
        if FTabButtons[I] <> nil then
          AfterTabs := Max(AfterTabs, FTabButtons[I].Position.X +
            FTabButtons[I].Width + PANE_TAB_SPACING);
      FAddButton.Position.X := Min(AfterTabs,
        Max(PANE_TAB_MARGIN, FTabBar.Width - BtnSize - PANE_TAB_MARGIN));
      FAddButton.Position.Y := (BarSize - BtnSize) / 2;
    end;
    if FAddButton.Visible then
      FAddButton.BringToFront;
  end;
end;

procedure TnbDockingPaneHost.HandleTabBarResize(Sender: TObject);
begin
  LayoutTabBarChildren;
end;

procedure TnbDockingPaneHost.RebuildTabButtons;

  function MeasureCaptionWidth(const ACaption: string): Single;
  var
    Canvas: TCanvas;
    SavedFont: TFont;
  begin
    Canvas := TCanvasManager.MeasureCanvas;
    SavedFont := TFont.Create;
    try
      SavedFont.Assign(Canvas.Font);
      Canvas.Font.Size := 12;
      Result := Canvas.TextWidth(ACaption);
    finally
      Canvas.Font.Assign(SavedFont);
      SavedFont.Free;
    end;
  end;

var
  I: Integer;
  Btn: TRectangle;
  Txt: TText;
  CloseBtn: TRectangle;
  CloseGlyph: TText;
  BtnWidth, BtnHeight, Pos, BarSize: Single;
  TextIsVertical, IsHorizontal: Boolean;
begin
  if (FTabBar = nil) or (FTabButtons = nil) or (FTabs = nil) then Exit;

  // A rebuild can run inside a tab's MouseUp/MouseDown callback. FMX still
  // accesses that control after the callback returns. Release detaches it now
  // and lets the FMX release pool destroy it after event dispatch completes.
  while FTabButtons.Count > 0 do
    FTabButtons.Extract(FTabButtons[FTabButtons.Count - 1]).Release;
  if not FVisibleTabs then Exit;

  BarSize := FTabBarSize;
  Pos := PANE_TAB_MARGIN;
  for I := 0 to FTabs.Count - 1 do
  begin
    if IsEmptyTab(FTabs[I]) then Continue;

    {$IFDEF MACOS}
    Btn := TPaneTabButton.Create(Self);
    Btn.DragMode := TDragMode.dmAutomatic;
    {$ELSE}
    Btn := TRectangle.Create(Self);
    {$ENDIF}
    FTabButtons.Add(Btn);
    Btn.Parent := FTabBar;
    Btn.Stored := False;
    Btn.Locked := True;
    Btn.Align := TAlignLayout.None;
    Btn.Tag := I;
    Btn.HitTest := True;
    Btn.XRadius := 6;
    Btn.YRadius := 6;
    Btn.OnMouseDown := HandleTabButtonMouseDown;
    Btn.OnMouseMove := HandleTabButtonMouseMove;
    Btn.OnMouseUp := HandleTabButtonMouseUp;
    Btn.OnDblClick := HandleTabButtonDblClick;
    Btn.OnMouseEnter := HandleTabButtonMouseEnter;
    Btn.OnMouseLeave := HandleTabButtonMouseLeave;
    Btn.Stroke.Kind := TBrushKind.Solid;
    Btn.Stroke.Color := BlendAlphaColor(FAccentColor, FTabBarColor, 0.34);
    if I = FActiveTabIndex then
      Btn.Fill.Color := FTabActiveColor
    else
      Btn.Fill.Color := FTabInactiveColor;

    Txt := TText.Create(Self);
    Txt.Parent := Btn;
    Txt.Stored := False;
    Txt.Locked := True;
    Txt.Align := TAlignLayout.Client;
    Txt.Text := CaptionForTab(FTabs[I], FTabs[I].Caption);
    Txt.TextSettings.HorzAlign := TTextAlign.Center;
    Txt.TextSettings.VertAlign := TTextAlign.Center;
    Txt.TextSettings.Font.Size := 12;
    Txt.TextSettings.FontColor := FTabTextColor;
    Txt.WordWrap := False;
    Txt.TextSettings.Trimming := TTextTrimming.Character;
    Txt.HitTest := False;

    IsHorizontal := not (FTabPosition in [dtpLeft, dtpRight]);

    TextIsVertical := FTabTextDirection = ttdVertical;
    if FTabTextDirection = ttdAuto then
      TextIsVertical := FTabPosition in [dtpLeft, dtpRight];
    if TextIsVertical then
      Txt.RotationAngle := -90
    else
      Txt.RotationAngle := 0;

    if IsHorizontal then
      Txt.Margins.Right := PANE_TAB_CLOSE_SIZE + 8;
    if not IsHorizontal then
    begin
      BtnWidth := BarSize - PANE_TAB_CROSS_MARGIN * 2;
      BtnHeight := 88;
      Btn.Position.X := PANE_TAB_CROSS_MARGIN;
      Btn.Position.Y := Pos;
      Pos := Pos + BtnHeight + PANE_TAB_SPACING;
    end
    else
    begin
      BtnWidth := Max(PANE_TAB_MIN_WIDTH,
        Ceil(MeasureCaptionWidth(Txt.Text)) + PANE_TAB_CLOSE_SIZE +
          PANE_TAB_TEXT_PADDING);
      BtnHeight := BarSize - PANE_TAB_CROSS_MARGIN * 2;
      Btn.Position.X := Pos;
      Btn.Position.Y := PANE_TAB_CROSS_MARGIN;
      Pos := Pos + BtnWidth + PANE_TAB_SPACING;
    end;
    Btn.Width := BtnWidth;
    Btn.Height := BtnHeight;
    Btn.TagFloat := BtnWidth;

    (* Кнопка ✕ только для горизонтальных табов *)
    if IsHorizontal then
    begin
      CloseBtn := TRectangle.Create(Self);
      CloseBtn.Parent := Btn;
      CloseBtn.Stored := False;
      CloseBtn.Locked := True;
      CloseBtn.Align := TAlignLayout.None;
      CloseBtn.Width := PANE_TAB_CLOSE_SIZE;
      CloseBtn.Height := PANE_TAB_CLOSE_SIZE;
      CloseBtn.Position.X := BtnWidth - PANE_TAB_CLOSE_SIZE - 4;
      CloseBtn.Position.Y := (BtnHeight - PANE_TAB_CLOSE_SIZE) / 2;
      CloseBtn.Fill.Kind := TBrushKind.None;
      CloseBtn.Stroke.Kind := TBrushKind.None;
      CloseBtn.XRadius := 4;
      CloseBtn.YRadius := 4;
      CloseBtn.HitTest := True;
      CloseBtn.Tag := I;
      CloseBtn.OnMouseDown := HandleTabCloseButtonMouseDown;
      CloseBtn.OnMouseEnter := HandleTabCloseButtonMouseEnter;
      CloseBtn.OnMouseLeave := HandleTabCloseButtonMouseLeave;

      CloseGlyph := TText.Create(Self);
      CloseGlyph.Parent := CloseBtn;
      CloseGlyph.Stored := False;
      CloseGlyph.Locked := True;
      CloseGlyph.Align := TAlignLayout.Client;
      CloseGlyph.Text := PANE_TAB_ICON_CLOSE;
      CloseGlyph.TextSettings.HorzAlign := TTextAlign.Center;
      CloseGlyph.TextSettings.VertAlign := TTextAlign.Center;
      CloseGlyph.TextSettings.Font.Family := PANE_TAB_ICON_FONT;
      CloseGlyph.TextSettings.Font.Size := 11;
      CloseGlyph.TextSettings.FontColor := FTabTextColor;
      CloseGlyph.HitTest := False;
    end;
  end;
  LayoutTabBarChildren;
end;

procedure TnbDockingPaneHost.HandleAddButtonClick(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Content: TnbDockingPaneContent;
  Caption: string;
begin
  if Button <> TMouseButton.mbLeft then Exit;

  if Assigned(FOnAddRequested) then
  begin
    FOnAddRequested(Self);
    Exit;
  end;

  Content := nil;
  if Assigned(FOnContentNeeded) then
    FOnContentNeeded(Self, Content);
  if Content = nil then
    Content := CreateDefaultContent;

  if Content.Caption = '' then
    Content.Caption := NextPaneCaption;
  Caption := Content.Caption;
  AddTabWithContent(Caption, Content);
end;

procedure TnbDockingPaneHost.HandleAddButtonMouseEnter(Sender: TObject);
begin
  if FAddButton = nil then Exit;
  FAddButton.Fill.Kind := TBrushKind.Solid;
  FAddButton.Fill.Color := BlendAlphaColor(FTabHoverColor, FTabBarColor, 0.42);
end;

procedure TnbDockingPaneHost.HandleAddButtonMouseLeave(Sender: TObject);
begin
  if FAddButton = nil then Exit;
  FAddButton.Fill.Kind := TBrushKind.None;
end;

procedure TnbDockingPaneHost.HandleTreeChanged(Sender: TPaneTree);
begin
  ValidateFocusMode;
  if not FBuilding then
    RebuildVisualTree;
  if not FBuilding then
    RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetInitialContent(AContent: TnbDockingPaneContent);
begin
  if FTree.Root <> nil then
    raise EDockingError.Create('TnbDockingPaneHost.SetInitialContent: tree is not empty');
  if AContent = nil then
    raise EDockingError.Create('TnbDockingPaneHost.SetInitialContent: nil content');

  AContent.Parent := nil;
  WireContent(AContent);

  FTree.SetRootContent(AContent);
  InternalSetActive(FTree.FirstLeaf);
end;

procedure TnbDockingPaneHost.ReplaceTreeRoot(ANode: TPaneNode;
  AActiveLeaf: TPaneLeaf);

  procedure WireNode(ANode: TPaneNode);
  var
    Split: TPaneSplit;
    I: Integer;
  begin
    if ANode = nil then Exit;
    if ANode is TPaneLeaf then
    begin
      if TPaneLeaf(ANode).Content <> nil then
      begin
        TPaneLeaf(ANode).Content.Parent := nil;
        WireContent(TPaneLeaf(ANode).Content);
      end;
      Exit;
    end;

    Split := ANode.AsSplit;
    if Split = nil then Exit;
    for I := 0 to Split.ChildCount - 1 do
      WireNode(Split.Children[I]);
  end;

begin
  WireNode(ANode);
  FBuilding := True;
  try
    FTree.SetRootNode(ANode);
  finally
    FBuilding := False;
  end;

  FActiveLeaf := nil;
  if AActiveLeaf = nil then
    AActiveLeaf := FTree.FirstLeaf;
  InternalSetActive(AActiveLeaf);
  ValidateFocusMode;
  RebuildVisualTree;
end;

procedure TnbDockingPaneHost.ReplaceTabTree(AIndex: Integer; ANode: TPaneNode;
  AActiveLeaf: TPaneLeaf);

  procedure WireNode(ANode: TPaneNode);
  var
    Split: TPaneSplit;
    I: Integer;
  begin
    if ANode = nil then Exit;
    if ANode is TPaneLeaf then
    begin
      if TPaneLeaf(ANode).Content <> nil then
      begin
        TPaneLeaf(ANode).Content.Parent := nil;
        WireContent(TPaneLeaf(ANode).Content);
      end;
      Exit;
    end;

    Split := ANode.AsSplit;
    if Split = nil then Exit;
    for I := 0 to Split.ChildCount - 1 do
      WireNode(Split.Children[I]);
  end;

var
  Tab: TPaneHostTab;
begin
  if (FTabs = nil) or (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;

  Tab := FTabs[AIndex];
  WireNode(ANode);

  FBuilding := True;
  try
    Tab.Tree.SetRootNode(ANode);
  finally
    FBuilding := False;
  end;

  if AActiveLeaf = nil then
    AActiveLeaf := Tab.Tree.FirstLeaf;
  Tab.ActiveLeaf := AActiveLeaf;
  if (Tab.Tree.LeafCount > 1) and (Tab.Caption <> '') then
    Tab.CustomCaption := True
  else
    UpdateTabCaptionFromTree(Tab);

  if AIndex = FActiveTabIndex then
  begin
    FTree := Tab.Tree;
    FActiveLeaf := nil;
    InternalSetActive(AActiveLeaf);
    RebuildVisualTree;
  end;
  RebuildTabButtons;
end;

function TnbDockingPaneHost.SplitActive(ADirection: TSplitDirection;
  ANewContent: TnbDockingPaneContent): TPaneLeaf;
begin
  Result := nil;
  if FActiveLeaf = nil then Exit;

  if ANewContent = nil then
  begin
    if Assigned(FOnContentNeeded) then
      FOnContentNeeded(Self, ANewContent);
    if ANewContent = nil then Exit;
  end;

  Result := SplitAt(FActiveLeaf, ADirection, ANewContent);
end;

function TnbDockingPaneHost.SplitAt(ATarget: TPaneLeaf;
  ADirection: TSplitDirection; ANewContent: TnbDockingPaneContent): TPaneLeaf;
var
  NewLeaf: TPaneLeaf;
begin
  ANewContent.Parent := nil;
  WireContent(ANewContent);

  NewLeaf := FTree.SplitLeaf(ATarget, ADirection, ANewContent);
  Result := NewLeaf;
  InternalSetActive(NewLeaf);
  if (FTabs <> nil) and (FActiveTabIndex >= 0)
     and (FActiveTabIndex < FTabs.Count) then
    UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
  RebuildTabButtons;
end;

function TnbDockingPaneHost.SplitTabInBackground(AIndex: Integer;
  ADirection: TSplitDirection; ANewContent: TnbDockingPaneContent): TPaneLeaf;
begin
  Result := nil;
  var Tree := TabTree(AIndex);
  if (Tree = nil) or (Tree.Root = nil) or (ANewContent = nil) then Exit;
  ANewContent.Parent := nil;
  WireContent(ANewContent);
  // The host renders only FTree. Leave both tabs' active leaves untouched.
  var SavedOnChanged := Tree.OnChanged;
  Tree.OnChanged := nil;
  try
    Result := Tree.SplitRoot(ADirection, ANewContent);
  finally
    Tree.OnChanged := SavedOnChanged;
  end;
  UpdateTabCaptionFromTree(FTabs[AIndex]);
  if Tree = FTree then RebuildVisualTree;
  RebuildTabButtons;
end;

function TnbDockingPaneHost.SplitRoot(ADirection: TSplitDirection;
  ANewContent: TnbDockingPaneContent): TPaneLeaf;
begin
  Result := nil;
  if (FTree = nil) or (ANewContent = nil) then Exit;

  ANewContent.Parent := nil;
  WireContent(ANewContent);

  Result := FTree.SplitRoot(ADirection, ANewContent);
  InternalSetActive(Result);
  if (FTabs <> nil) and (FActiveTabIndex >= 0)
     and (FActiveTabIndex < FTabs.Count) then
    UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
  RebuildVisualTree;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.CloseActive;
var
  ToClose: TPaneLeaf;
  ToCloseContent: TnbDockingPaneContent;
  Index: Integer;
begin
  if FActiveLeaf = nil then Exit;
  Index := FActiveTabIndex;
  if not PrepareClose(Index, FActiveLeaf) then Exit;
  ToClose := FActiveLeaf;
  ToCloseContent := ToClose.Content;

  if ToCloseContent <> nil then
  begin
    ToCloseContent.Deactivate;
    (* Parent := nil — иначе FMX уничтожит контент каскадом при rebuild. *)
    ToCloseContent.Parent := nil;
  end;

  (* FActiveLeaf := nil ДО CloseLeaf: иначе после Free листа указатель
     повиснет, а RebuildVisualTree → InternalSetActive прочитает Content. *)
  FActiveLeaf := nil;

  FTree.CloseLeaf(ToClose);
  RemoveActiveTabIfEmpty;
  if (FTabs <> nil) and (FActiveTabIndex >= 0)
     and (FActiveTabIndex < FTabs.Count) then
    UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
  RebuildTabButtons;

  (* Free контента откладываем: мы внутри стека OnClick кнопки "x",
     которая является потомком ToCloseContent. Синхронный Free убьёт
     кнопку, FMX вернётся в TSpeedButton.Click → AV. *)
  if ToCloseContent <> nil then
  begin
    ToCloseContent.Release;
  end;

  if FTree <> nil then
    InternalSetActive(FTree.FirstLeaf);

  (* Пустое дерево: InternalSetActive вышел рано (nil = nil) — стреляем
     событием вручную для внешних подписчиков. *)
  if (FActiveLeaf = nil) and Assigned(FOnActiveLeafChanged) then
    FOnActiveLeafChanged(Self, nil, nil);
end;

procedure TnbDockingPaneHost.ActivateContent(AContent: TnbDockingPaneContent);
var
  Leaf: TPaneLeaf;
begin
  Leaf := FindLeafByContent(AContent);
  if Leaf <> nil then InternalSetActive(Leaf);
end;

procedure TnbDockingPaneHost.SetWorkspaceContentVisible(AVisible: Boolean);
begin
  if FWorkspaceLayout <> nil then
    FWorkspaceLayout.Visible := AVisible;
end;

function TnbDockingPaneHost.IsEmpty: Boolean;
begin
  Result := FTree.Root = nil;
end;

function TnbDockingPaneHost.ActiveLeafContent: TnbDockingPaneContent;
begin
  if FActiveLeaf <> nil then
    Result := FActiveLeaf.Content
  else
    Result := nil;
end;

function TnbDockingPaneHost.TakeActiveContent: TnbDockingPaneContent;
var
  ToClose: TPaneLeaf;
begin
  Result := nil;
  if FActiveLeaf = nil then Exit;

  ToClose := FActiveLeaf;
  Result := ToClose.Content;
  if Result = nil then Exit;

  (* CloseActive минус Free контента — caller перевесит его на новый Parent. *)
  Result.Deactivate;
  Result.SetActive(False);
  UnwireContent(Result);
  Result.Parent := nil;

  FActiveLeaf := nil;
  FTree.CloseLeaf(ToClose);
  InternalSetActive(FTree.FirstLeaf);
  if (FTabs <> nil) and (FActiveTabIndex >= 0)
     and (FActiveTabIndex < FTabs.Count) then
    UpdateTabCaptionFromTree(FTabs[FActiveTabIndex]);
  RebuildTabButtons;

  if (FActiveLeaf = nil) and Assigned(FOnActiveLeafChanged) then
    FOnActiveLeafChanged(Self, nil, nil);
end;

function TnbDockingPaneHost.ActiveLeafBounds: TRectF;
begin
  Result := LeafBounds(FActiveLeaf);
end;

function TnbDockingPaneHost.TakeLeafContent(ALeaf: TPaneLeaf): TnbDockingPaneContent;
begin
  if ALeaf = nil then Exit(nil);
  if ALeaf <> FActiveLeaf then
    InternalSetActive(ALeaf);
  Result := TakeActiveContent;
end;

procedure TnbDockingPaneHost.NotifyHeaderDrag(ALeaf: TPaneLeaf;
  APhase: TPaneHeaderDragPhase; const AScreenPt: TPointF);
begin
  if FFocusMode then Exit;
  if Assigned(FOnHeaderDrag) then
    FOnHeaderDrag(Self, ALeaf, APhase, AScreenPt);
end;

procedure TnbDockingPaneHost.EnterFocusMode;
begin
  FocusMode := True;
end;

procedure TnbDockingPaneHost.ExitFocusMode;
begin
  FocusMode := False;
end;

procedure TnbDockingPaneHost.ToggleFocusMode;
begin
  FocusMode := not FFocusMode;
end;

procedure TnbDockingPaneHost.SetFocusMode(AValue: Boolean);
begin
  if AValue and (FTree.LeafCount <= 1) then
    AValue := False;
  if FFocusMode = AValue then Exit;

  FFocusMode := AValue;
  if Assigned(FOnFocusModeChanged) then
    FOnFocusModeChanged(Self);
  RebuildVisualTree;
end;

procedure TnbDockingPaneHost.ValidateFocusMode;
begin
  if FFocusMode and ((FTree = nil) or (FTree.LeafCount < 2)) then
  begin
    FFocusMode := False;
    if Assigned(FOnFocusModeChanged) then
      FOnFocusModeChanged(Self);
  end;
end;

procedure TnbDockingPaneHost.SetAutoBuildDesignChildren(AValue: Boolean);
begin
  if FAutoBuildDesignChildren = AValue then Exit;
  FAutoBuildDesignChildren := AValue;
  if FAutoBuildDesignChildren then
    RebuildTreeFromDesignChildren;
end;

procedure TnbDockingPaneHost.SetDesignChildrenOrientation(
  AValue: TPaneOrientation);
begin
  if FDesignChildrenOrientation = AValue then Exit;
  FDesignChildrenOrientation := AValue;
  RebuildTreeFromDesignChildren;
end;

procedure TnbDockingPaneHost.SetDesignChildrenLayoutMode(
  AValue: TDesignChildrenLayoutMode);
begin
  if FDesignChildrenLayoutMode = AValue then Exit;
  FDesignChildrenLayoutMode := AValue;
  RebuildTreeFromDesignChildren;
end;

procedure TnbDockingPaneHost.SetVisibleTabs(AValue: Boolean);
begin
  if FVisibleTabs = AValue then Exit;
  FVisibleTabs := AValue;
  UpdateTabBarChrome;
end;

procedure TnbDockingPaneHost.SetShowAddButton(AValue: Boolean);
begin
  if FShowAddButton = AValue then Exit;
  FShowAddButton := AValue;
  UpdateTabBarChrome;
end;

procedure TnbDockingPaneHost.SetTabBarSize(AValue: Single);
begin
  if AValue < 28 then AValue := 28;
  if SameValue(FTabBarSize, AValue) then Exit;
  FTabBarSize := AValue;
  UpdateTabBarChrome;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetTabPosition(AValue: TnbDockingTabPosition);
begin
  if FTabPosition = AValue then Exit;
  FTabPosition := AValue;
  UpdateTabBarChrome;
end;

procedure TnbDockingPaneHost.SetTabTextDirection(
  AValue: TnbDockingTabTextDirection);
begin
  if FTabTextDirection = AValue then Exit;
  FTabTextDirection := AValue;
  UpdateTabBarChrome;
end;

procedure TnbDockingPaneHost.UpdateTabBarChrome;
var
  BarSize: Single;
  NewPadding: TRectF;
begin
  if FTabBar = nil then Exit;

  BarSize := FTabBarSize;
  FTabBar.Fill.Color := FTabBarColor;
  FTabBar.Visible := FVisibleTabs;

  (* Считаем целевой Padding заранее, не трогая Self.Padding - присваивание
     Padding триггерит полный realign всего контента активной вкладки
     (может быть тяжёлым, если там большой список). Раньше здесь сначала
     обнулялось, а через несколько строк выставлялось обратно - два полных
     realign'а на КАЖДЫЙ Resize, даже если итоговое значение не менялось
     (600мс-1.1с на вызов при большом списке в активной вкладке). *)
  NewPadding := RectF(0, 0, 0, 0);
  if FTabBarHost <> nil then
  begin
    if FTabBar.Parent <> FTabBarHost then
      FTabBar.Parent := FTabBarHost;
    FTabBar.Align := TAlignLayout.Client;
  end
  else
  begin
    case FTabPosition of
      dtpBottom:
        begin
          FTabBar.Align := TAlignLayout.None;
          FTabBar.Position.X := 0;
          FTabBar.Position.Y := Height - BarSize;
          FTabBar.Width := Width;
          FTabBar.Height := BarSize;
          if FVisibleTabs then
            NewPadding.Bottom := BarSize;
        end;
      dtpLeft:
        begin
          FTabBar.Align := TAlignLayout.None;
          FTabBar.Position.X := 0;
          FTabBar.Position.Y := 0;
          FTabBar.Width := BarSize;
          FTabBar.Height := Height;
          if FVisibleTabs then
            NewPadding.Left := BarSize;
        end;
      dtpRight:
        begin
          FTabBar.Align := TAlignLayout.None;
          FTabBar.Position.X := Width - BarSize;
          FTabBar.Position.Y := 0;
          FTabBar.Width := BarSize;
          FTabBar.Height := Height;
          if FVisibleTabs then
            NewPadding.Right := BarSize;
        end;
    else
      FTabBar.Align := TAlignLayout.None;
      FTabBar.Position.X := 0;
      FTabBar.Position.Y := 0;
      FTabBar.Width := Width;
      FTabBar.Height := BarSize;
      if FVisibleTabs then
        NewPadding.Top := BarSize;
    end;
  end;

  if (Padding.Rect.Left <> NewPadding.Left) or (Padding.Rect.Top <> NewPadding.Top)
    or (Padding.Rect.Right <> NewPadding.Right) or (Padding.Rect.Bottom <> NewPadding.Bottom) then
    Padding.Rect := NewPadding;

  if FVisibleTabs then
    FTabBar.BringToFront;

  LayoutTabBarChildren;

  if FAddGlyph <> nil then
    FAddGlyph.TextSettings.FontColor := FTabTextColor;

end;

procedure TnbDockingPaneHost.SetTabBarColor(AValue: TAlphaColor);
begin
  if FTabBarColor = AValue then Exit;
  FTabBarColor := AValue;
  if FTabBar <> nil then
    FTabBar.Fill.Color := FTabBarColor;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetTabActiveColor(AValue: TAlphaColor);
begin
  if FTabActiveColor = AValue then Exit;
  FTabActiveColor := AValue;
  UpdateTabButtonStates;
end;

procedure TnbDockingPaneHost.SetTabInactiveColor(AValue: TAlphaColor);
begin
  if FTabInactiveColor = AValue then Exit;
  FTabInactiveColor := AValue;
  UpdateTabButtonStates;
end;

procedure TnbDockingPaneHost.SetTabHoverColor(AValue: TAlphaColor);
begin
  if FTabHoverColor = AValue then Exit;
  FTabHoverColor := AValue;
end;

procedure TnbDockingPaneHost.SetTabTextColor(AValue: TAlphaColor);
begin
  if FTabTextColor = AValue then Exit;
  FTabTextColor := AValue;
  if FAddGlyph <> nil then
    FAddGlyph.TextSettings.FontColor := FTabTextColor;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetAccentColor(AValue: TAlphaColor);
begin
  if FAccentColor = AValue then Exit;
  FAccentColor := AValue;
  RebuildTabButtons;
end;

procedure TnbDockingPaneHost.SetBackgroundColor(AValue: TAlphaColor);
var
  Cover: TRectangle;
begin
  if FBackgroundColor = AValue then Exit;
  FBackgroundColor := AValue;
  if FBackgroundRect <> nil then
    FBackgroundRect.Fill.Color := FBackgroundColor;
  for Cover in FSplitterCovers do
    Cover.Fill.Color := FBackgroundColor;
  RebuildVisualTree;
end;

procedure TnbDockingPaneHost.SyncBgFromContent(AContent: TnbDockingPaneContent);
var
  NewColor: TAlphaColor;
  Cover: TRectangle;
begin
  if AContent = nil then Exit;
  NewColor := AContent.HeaderBgColor;
  if FBackgroundColor = NewColor then Exit;
  FBackgroundColor := NewColor;
  FSplitterColor   := NewColor;
  if FBackgroundRect <> nil then
    FBackgroundRect.Fill.Color := NewColor;
  for Cover in FSplitterCovers do
    Cover.Fill.Color := NewColor;
end;

procedure TnbDockingPaneHost.HandleFocusItemMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Item: TPaneFocusItem;
begin
  if Button <> TMouseButton.mbLeft then Exit;
  if not (Sender is TPaneFocusItem) then Exit;

  Item := TPaneFocusItem(Sender);
  if not FFocusMode or FBuilding or (Item.Leaf = nil) or
     (Item.Leaf = FActiveLeaf) then Exit;

  // FMX still uses the clicked item after OnMouseDown returns.
  // Keep the sidebar and the visible slot alive through MouseUp.
  var Slot := FindSlotFor(FRootLayout, FActiveLeaf);
  if (Slot = nil) or (Item.Leaf.Content = nil) then Exit;
  if FActiveLeaf.Content <> nil then
    FActiveLeaf.Content.Parent := nil;
  Slot.TagObject := Item.Leaf;
  Item.Leaf.Content.Parent := Slot;
  Item.Leaf.Content.Align := TAlignLayout.Client;
  InternalSetActive(Item.Leaf);
  RefreshFocusSidebar;
end;

function TnbDockingPaneHost.LeafBounds(ALeaf: TPaneLeaf): TRectF;
var
  Slot: TLayout;
  Pt1, Pt2: TPointF;
begin
  Result := RectF(0, 0, 0, 0);
  if ALeaf = nil then Exit;

  Slot := FindSlotFor(FRootLayout, ALeaf);
  if Slot = nil then Exit;

  Pt1 := Slot.LocalToAbsolute(PointF(0, 0));
  Pt2 := Slot.LocalToAbsolute(PointF(Slot.Width, Slot.Height));
  Pt1 := Self.AbsoluteToLocal(Pt1);
  Pt2 := Self.AbsoluteToLocal(Pt2);
  Result := RectF(Pt1.X, Pt1.Y, Pt2.X, Pt2.Y);
end;

function TnbDockingPaneHost.FindLeafAt(const APt: TPointF): TPaneLeaf;
var
  Found: TPaneLeaf;
begin
  Found := nil;
  if FTree <> nil then
    FTree.EnumerateLeaves(
      procedure(ALeaf: TPaneLeaf)
      var
        B: TRectF;
      begin
        if Found <> nil then Exit;
        B := LeafBounds(ALeaf);
        if (B.Width <= 0) or (B.Height <= 0) then Exit;
        if (APt.X >= B.Left) and (APt.X <= B.Right)
           and (APt.Y >= B.Top) and (APt.Y <= B.Bottom) then
          Found := ALeaf;
      end);
  Result := Found;
end;

function TnbDockingPaneHost.FindSlotFor(AContainer: TFmxObject;
  ALeaf: TPaneLeaf): TLayout;
var
  I: Integer;
  Child: TFmxObject;
begin
  Result := nil;
  if (AContainer = nil) or (ALeaf = nil) then Exit;
  for I := 0 to AContainer.ChildrenCount - 1 do
  begin
    Child := AContainer.Children[I];
    if (Child is TLayout) and (TLayout(Child).TagObject = ALeaf) then
      Exit(TLayout(Child));
    Result := FindSlotFor(Child, ALeaf);
    if Result <> nil then Exit;
  end;
end;

procedure TnbDockingPaneHost.SetActiveLeaf(AValue: TPaneLeaf);
begin
  InternalSetActive(AValue);
end;

procedure TnbDockingPaneHost.InternalSetActive(ALeaf: TPaneLeaf);
var
  OldLeaf: TPaneLeaf;
begin
  if ALeaf = FActiveLeaf then Exit;
  OldLeaf := FActiveLeaf;

  if (OldLeaf <> nil) and (OldLeaf.Content <> nil) then
  begin
    OldLeaf.Content.Deactivate;
    OldLeaf.Content.SetActive(False);
  end;

  FActiveLeaf := ALeaf;
  SaveActiveTabState;

  if (FActiveLeaf <> nil) and (FActiveLeaf.Content <> nil) then
  begin
    FActiveLeaf.Content.SetActive(True);
    FActiveLeaf.Content.Activate;
    if FAutoMatchBg then
      SyncBgFromContent(FActiveLeaf.Content);
  end;

  if Assigned(FOnActiveLeafChanged) then
    FOnActiveLeafChanged(Self, OldLeaf, FActiveLeaf);
end;

function TnbDockingPaneHost.FindLeafByContent(
  AContent: TnbDockingPaneContent): TPaneLeaf;
var
  Found: TPaneLeaf;
begin
  Found := nil;
  FTree.EnumerateLeaves(
    procedure(ALeaf: TPaneLeaf)
    begin
      if (Found = nil) and (ALeaf.Content = AContent) then
        Found := ALeaf;
    end);
  Result := Found;
end;

procedure TnbDockingPaneHost.DetachAllContents;
var
  I: Integer;
  Tree: TPaneTree;
begin
  if (FTabs <> nil) and (FTabs.Count > 0) then
    for I := 0 to FTabs.Count - 1 do
    begin
      Tree := FTabs[I].Tree;
      if Tree = nil then Continue;
      Tree.EnumerateLeaves(
        procedure(ALeaf: TPaneLeaf)
        begin
          if (ALeaf.Content <> nil) and (ALeaf.Content.Parent <> nil) then
            ALeaf.Content.Parent := nil;
        end);
    end
  else if FTree <> nil then
    FTree.EnumerateLeaves(
      procedure(ALeaf: TPaneLeaf)
      begin
        if (ALeaf.Content <> nil) and (ALeaf.Content.Parent <> nil) then
          ALeaf.Content.Parent := nil;
      end);
end;

procedure TnbDockingPaneHost.RebuildVisualTree;
begin
  if FBuilding then Exit;
  FBuilding := True;
  try
    DetachAllContents;
    FDesignSplitters.Clear;
    FSplitterInfos.Clear;
    FSplitterCovers.Clear;

    FRootLayout.Free;
    FRootLayout := TLayout.Create(Self);
    FRootLayout.Parent := FWorkspaceLayout;
    FRootLayout.Stored := False;
    FRootLayout.Locked := True;
    FRootLayout.Align := TAlignLayout.Client;
    FRootLayout.Visible := True;
    FRootLayout.HitTest := True;
    if FBackgroundRect <> nil then
      FBackgroundRect.SendToBack;

    if FFocusMode then
    begin
      RebuildFocusVisualTree;
      Exit;
    end;

    if FTree.Root <> nil then
      BuildNode(FTree.Root, FRootLayout, TAlignLayout.Client, 0);

    (* После rebuild активность нужно восстановить — карточка-то живая,
       но её Stroke могла сброситься, если контент пересоздан. *)
    if (FActiveLeaf <> nil) and (FActiveLeaf.Content <> nil) then
      FActiveLeaf.Content.SetActive(True);
  finally
    FBuilding := False;
  end;
end;

procedure TnbDockingPaneHost.RefreshFocusSidebar;
var
  Sidebar, Child, Field: TFmxObject;
  Item: TPaneFocusItem;
  Bg, TextColor, Surface, Selected, Muted: TAlphaColor;

  function Blend(C1, C2: TAlphaColor; W2: Single): TAlphaColor;
  var
    W1: Single;
  begin
    if W2 < 0 then W2 := 0;
    if W2 > 1 then W2 := 1;
    W1 := 1 - W2;
    Result :=
      (Round(((C1 shr 24) and $FF) * W1 + ((C2 shr 24) and $FF) * W2) shl 24) or
      (Round(((C1 shr 16) and $FF) * W1 + ((C2 shr 16) and $FF) * W2) shl 16) or
      (Round(((C1 shr 8) and $FF) * W1 + ((C2 shr 8) and $FF) * W2) shl 8) or
      Round((C1 and $FF) * W1 + (C2 and $FF) * W2);
  end;
begin
  if (FActiveLeaf = nil) or (FRootLayout = nil) then Exit;
  if FActiveLeaf.Content <> nil then
  begin
    Bg := FActiveLeaf.Content.HeaderBgColor;
    TextColor := FActiveLeaf.Content.HeaderTextColor;
  end
  else
  begin
    Bg := FBackgroundColor;
    TextColor := TAlphaColor($FFE0E0E0);
  end;

  Surface := Blend(Bg, TextColor, 0.08);
  Selected := Blend(Bg, TextColor, 0.16);
  Muted := Blend(TextColor, Bg, 0.42);

  for Sidebar in FRootLayout.Children do
    if Sidebar is TPaneFocusSidebar then
      for Child in Sidebar.Children do
        if Child is TPaneFocusItem then
        begin
          Item := TPaneFocusItem(Child);
          if Item.Leaf = FActiveLeaf then
            Item.Fill.Color := Selected
          else
            Item.Fill.Color := TAlphaColor(0);
          for Field in Item.Children do
            if Field is TLabel then
              if TLabel(Field).Align = TAlignLayout.Top then
              begin
                TLabel(Field).TextSettings.FontColor := TextColor;
                if Item.Leaf.Content <> nil then
                  TLabel(Field).Text := Item.Leaf.Content.Caption;
              end
              else
                TLabel(Field).TextSettings.FontColor := Muted;
        end
        else if Child is TRectangle then
          TRectangle(Child).Fill.Color := Surface
        else if Child is TLabel then
          TLabel(Child).TextSettings.FontColor := Muted;
end;

procedure TnbDockingPaneHost.RebuildFocusVisualTree;
var
  Sidebar: TLayout;
  SidebarBg: TRectangle;
  TitleLabel, ItemTitle, ItemSubTitle: TLabel;
  Item: TPaneFocusItem;
  TopOffset: Single;
  CountText: string;
begin
  if FActiveLeaf = nil then
    FActiveLeaf := FTree.FirstLeaf;
  if FActiveLeaf = nil then Exit;

  CountText := FTree.LeafCount.ToString;
  Sidebar := TPaneFocusSidebar.Create(Self);
  Sidebar.Parent := FRootLayout;
  Sidebar.Align := TAlignLayout.Left;
  Sidebar.Width := 210;
  Sidebar.Padding.Rect := RectF(8, 12, 8, 8);

  SidebarBg := TRectangle.Create(Self);
  SidebarBg.Parent := Sidebar;
  SidebarBg.Align := TAlignLayout.Contents;
  SidebarBg.Stroke.Kind := TBrushKind.None;
  SidebarBg.HitTest := False;
  SidebarBg.SendToBack;

  TitleLabel := TLabel.Create(Self);
  TitleLabel.Parent := Sidebar;
  TitleLabel.Align := TAlignLayout.Top;
  TitleLabel.Height := 34;
  TitleLabel.Text := 'Panels - ' + CountText;
  TitleLabel.StyledSettings := [];
  TitleLabel.TextSettings.Font.Size := 12;
  TitleLabel.TextSettings.VertAlign := TTextAlign.Center;
  TitleLabel.HitTest := False;

  TopOffset := 44;
  FTree.EnumerateLeaves(
    procedure(ALeaf: TPaneLeaf)
    var
      CaptionText: string;
    begin
      if ALeaf.Content <> nil then
        CaptionText := ALeaf.Content.Caption
      else
        CaptionText := 'Panel';

      Item := TPaneFocusItem.Create(Self);
      Item.Parent := Sidebar;
      Item.Align := TAlignLayout.None;
      Item.Position.X := 0;
      Item.Position.Y := TopOffset;
      Item.Width := Sidebar.Width - Sidebar.Padding.Left - Sidebar.Padding.Right;
      Item.Height := 46;
      Item.Leaf := ALeaf;
      Item.XRadius := 6;
      Item.YRadius := 6;
      Item.Stroke.Kind := TBrushKind.None;
      Item.HitTest := True;
      Item.OnMouseDown := HandleFocusItemMouseDown;
      ItemTitle := TLabel.Create(Self);
      ItemTitle.Parent := Item;
      ItemTitle.Align := TAlignLayout.Top;
      ItemTitle.Height := 24;
      ItemTitle.Margins.Rect := RectF(10, 4, 8, 0);
      ItemTitle.Text := CaptionText;
      ItemTitle.StyledSettings := [];
      ItemTitle.TextSettings.Font.Size := 12;
      ItemTitle.TextSettings.VertAlign := TTextAlign.Center;
      ItemTitle.HitTest := False;

      ItemSubTitle := TLabel.Create(Self);
      ItemSubTitle.Parent := Item;
      ItemSubTitle.Align := TAlignLayout.Client;
      ItemSubTitle.Margins.Rect := RectF(10, 0, 8, 3);
      ItemSubTitle.Text := 'content';
      ItemSubTitle.StyledSettings := [];
      ItemSubTitle.TextSettings.Font.Size := 11;
      ItemSubTitle.TextSettings.VertAlign := TTextAlign.Center;
      ItemSubTitle.HitTest := False;

      TopOffset := TopOffset + 52;
    end);

  RefreshFocusSidebar;
  BuildLeaf(FActiveLeaf, FRootLayout, TAlignLayout.Client, 0);
  if FActiveLeaf.Content <> nil then
    FActiveLeaf.Content.SetActive(True);
end;

function TnbDockingPaneHost.BuildNode(ANode: TPaneNode; AContainer: TFmxObject;
  AAlign: TAlignLayout; ASize: Single): TFmxObject;
begin
  if ANode is TPaneLeaf then
    Result := TFmxObject(BuildLeaf(TPaneLeaf(ANode), AContainer, AAlign, ASize))
  else
    Result := BuildSplit(TPaneSplit(ANode), AContainer, AAlign, ASize);
end;

function TnbDockingPaneHost.BuildLeaf(ALeaf: TPaneLeaf; AContainer: TFmxObject;
  AAlign: TAlignLayout; ASize: Single): TLayout;
var
  Slot: TLayout;
begin
  (* Слот — тонкий контейнер; вся визуальная карточка живёт в Content. *)
  Slot := TLayout.Create(Self);
  Slot.Parent := AContainer;
  Slot.Align := AAlign;
  if AAlign = TAlignLayout.Left then Slot.Width := ASize
  else if AAlign = TAlignLayout.Top then Slot.Height := ASize;
  Slot.TagObject := ALeaf;

  if ALeaf.Content <> nil then
  begin
    ALeaf.Content.Parent := Slot;
    ALeaf.Content.Align := TAlignLayout.Client;
  end;

  Result := Slot;
end;

function TnbDockingPaneHost.CountSplitters(AContainer: TFmxObject): Integer;
var
  I: Integer;
begin
  Result := 0;
  if AContainer = nil then Exit;
  for I := 0 to AContainer.ChildrenCount - 1 do
    if AContainer.Children[I] is TSplitter then
      Inc(Result);
end;

function TnbDockingPaneHost.NodeAllowsResize(ANode: TPaneNode;
  AOrientation: TPaneOrientation): Boolean;
var
  Split: TPaneSplit;
  I: Integer;
  Side: TPaneResizeSide;
begin
  Result := False;
  if ANode = nil then Exit;

  if AOrientation = poHorizontal then
    Side := rsHorizontal
  else
    Side := rsVertical;

  if ANode is TPaneLeaf then
  begin
    Result := (TPaneLeaf(ANode).Content <> nil)
      and (Side in TPaneLeaf(ANode).Content.AllowResize);
    Exit;
  end;

  Split := ANode.AsSplit;
  if Split = nil then Exit(False);
  Result := False;
  for I := 0 to Split.ChildCount - 1 do
    if NodeAllowsResize(Split.Children[I], AOrientation) then
      Exit(True);
end;

function TnbDockingPaneHost.NodeMinSize(ANode: TPaneNode;
  AOrientation: TPaneOrientation): Single;
var
  Split: TPaneSplit;
  I: Integer;
begin
  Result := 50;
  if ANode = nil then Exit;

  if ANode is TPaneLeaf then
  begin
    if TPaneLeaf(ANode).Content = nil then Exit;
    if AOrientation = poHorizontal then
      Result := TPaneLeaf(ANode).Content.MinPaneWidth
    else
      Result := TPaneLeaf(ANode).Content.MinPaneHeight;
    Exit;
  end;

  Split := ANode.AsSplit;
  if Split = nil then Exit;
  Result := 0;
  for I := 0 to Split.ChildCount - 1 do
    Result := Result + NodeMinSize(Split.Children[I], AOrientation);
  if Split.Orientation = AOrientation then
    Result := Result + FSplitterSize * Max(0, Split.ChildCount - 1);
end;

function TnbDockingPaneHost.CanResizeBetween(ASplit: TPaneSplit;
  ALeftIdx: Integer): Boolean;
begin
  Result := (ASplit <> nil)
    and (ALeftIdx >= 0)
    and (ALeftIdx < ASplit.ChildCount - 1)
    and NodeAllowsResize(ASplit.Children[ALeftIdx], ASplit.Orientation)
    and NodeAllowsResize(ASplit.Children[ALeftIdx + 1], ASplit.Orientation);
end;

function TnbDockingPaneHost.BuildSplit(ASplit: TPaneSplit; AContainer: TFmxObject;
  AAlign: TAlignLayout; ASize: Single): TLayout;
var
  SplitLayout: TLayout;
  I: Integer;
  ChildAlign: TAlignLayout;
  AvailableSize, EffectiveSize, ChildSize, PixelScale: Single;
  SplitterCount: Integer;
  Splitter: TSplitter;
  Info: TSplitterInfo;
begin
  SplitLayout := TLayout.Create(Self);
  SplitLayout.Parent := AContainer;
  SplitLayout.Align := AAlign;
  if AAlign = TAlignLayout.Left then SplitLayout.Width := ASize
  else if AAlign = TAlignLayout.Top then SplitLayout.Height := ASize;
  SplitLayout.TagObject := ASplit;
  SplitLayout.OnResize := HandleSplitLayoutResize;

  (* FMX AlignObjects сортирует Top/Left-children по Position. Без
     BeginUpdate уже размещённый сплиттер получает Position.Y > 0, а новый
     pane (Position.Y = 0) попадает в AlignList ПЕРЕД ним — сплиттеры
     уезжают вниз. Один realign в EndUpdate сохраняет порядок вставки. *)
  SplitLayout.BeginUpdate;
  try
    (* SplitLayout c Align=Client ещё может не иметь размера — берём
       приближение, первый OnResize пересчитает. *)
    if AContainer is TControl then
    begin
      if ASplit.Orientation = poHorizontal then
        AvailableSize := TControl(AContainer).Width
      else
        AvailableSize := TControl(AContainer).Height;
      if AvailableSize <= 0 then AvailableSize := 800;
    end
    else
      AvailableSize := 800;
    SplitterCount := 0;
    for I := 0 to ASplit.ChildCount - 2 do
      if CanResizeBetween(ASplit, I) then
        Inc(SplitterCount);
    EffectiveSize := AvailableSize - (FSplitterSize * SplitterCount);
    if EffectiveSize <= 0 then
      EffectiveSize := AvailableSize;

    for I := 0 to ASplit.ChildCount - 1 do
    begin
      if ASplit.Orientation = poHorizontal then
        ChildAlign := TAlignLayout.Left
      else
        ChildAlign := TAlignLayout.Top;
      if I = ASplit.ChildCount - 1 then
        ChildAlign := TAlignLayout.Client;

      ChildSize := ASplit.GetSize(I) * EffectiveSize;
      ChildSize := Max(ChildSize, NodeMinSize(ASplit.Children[I],
        ASplit.Orientation));
      if ASplit.Orientation = poHorizontal then
        PixelScale := Abs(SplitLayout.AbsoluteScale.X)
      else
        PixelScale := Abs(SplitLayout.AbsoluteScale.Y);
      if PixelScale > 0 then
        ChildSize := Round(ChildSize * PixelScale) / PixelScale;

      BuildNode(ASplit.Children[I], SplitLayout, ChildAlign, ChildSize);

      if (I < ASplit.ChildCount - 1) and CanResizeBetween(ASplit, I) then
      begin
        Splitter := TSplitter.Create(Self);
        Splitter.Parent := SplitLayout;
        Splitter.ShowGrip := False;
        Splitter.Padding.Rect := RectF(0, 0, 0, 0);
        Splitter.Margins.Rect := RectF(0, 0, 0, 0);
        if ASplit.Orientation = poHorizontal then
        begin
          Splitter.Align := TAlignLayout.Left;
          Splitter.Width := FSplitterSize;
        end
        else
        begin
          Splitter.Align := TAlignLayout.Top;
          Splitter.Height := FSplitterSize;
        end;
        Splitter.MinSize := Max(NodeMinSize(ASplit.Children[I],
          ASplit.Orientation), NodeMinSize(ASplit.Children[I + 1],
          ASplit.Orientation));
        (* FMX TSplitter не эмитит OnMoved — capture мыши на drag,
           отпуск приходит в OnMouseUp. *)
        Splitter.OnMouseUp := HandleSplitterMouseUp;

        Info := TSplitterInfo.Create(ASplit, I);
        FSplitterInfos.Add(Info);
        Splitter.TagObject := Info;
        if (FSplitterColor shr 24) > 0 then
        begin
          var Cover := TRectangle.Create(Self);
          Cover.Parent := Splitter;
          Cover.Align := TAlignLayout.Contents;
          Cover.Fill.Color := FSplitterColor;
          Cover.Stroke.Kind := TBrushKind.None;
          Cover.HitTest := False;
          FSplitterCovers.Add(Cover);
        end
        else
          (* Цвет не задан — сплиттер полностью невидим (тянуть можно). *)
          Splitter.Opacity := 0;
      end;
    end;
  finally
    SplitLayout.EndUpdate;
  end;

  Result := SplitLayout;
end;

procedure TnbDockingPaneHost.HandleSplitLayoutResize(Sender: TObject);
var
  SplitLayout: TLayout;
  ASplit: TPaneSplit;
begin
  if FBuilding then Exit;
  if not (Sender is TLayout) then Exit;
  SplitLayout := TLayout(Sender);
  if not (SplitLayout.TagObject is TPaneSplit) then Exit;
  ASplit := TPaneSplit(SplitLayout.TagObject);
  RecalcSplitChildSizes(ASplit, SplitLayout);
end;

procedure TnbDockingPaneHost.RecalcSplitChildSizes(ASplit: TPaneSplit;
  ASplitLayout: TLayout);
var
  I: Integer;
  TotalSize, TotalSplitterSize, EffectiveSize, NewSize, PixelScale: Single;
  Obj: TFmxObject;
  PaneVisuals: TList<TFmxObject>;
begin
  if ASplit.ChildCount = 0 then Exit;
  if ASplit.Orientation = poHorizontal then
    TotalSize := ASplitLayout.Width
  else
    TotalSize := ASplitLayout.Height;
  TotalSplitterSize := FSplitterSize * CountSplitters(ASplitLayout);
  EffectiveSize := TotalSize - TotalSplitterSize;
  if EffectiveSize <= 0 then Exit;

  PaneVisuals := TList<TFmxObject>.Create;
  try
    for I := 0 to ASplitLayout.ChildrenCount - 1 do
    begin
      Obj := ASplitLayout.Children[I];
      if Obj is TSplitter then Continue;
      PaneVisuals.Add(Obj);
    end;

    (* Последний ребёнок Align=Client — он сам заберёт остаток. *)
    for I := 0 to PaneVisuals.Count - 2 do
    begin
      if I >= ASplit.ChildCount then Break;
      NewSize := ASplit.GetSize(I) * EffectiveSize;
      NewSize := Max(NewSize, NodeMinSize(ASplit.Children[I],
        ASplit.Orientation));
      if ASplit.Orientation = poHorizontal then
        PixelScale := Abs(ASplitLayout.AbsoluteScale.X)
      else
        PixelScale := Abs(ASplitLayout.AbsoluteScale.Y);
      if PixelScale > 0 then
        NewSize := Round(NewSize * PixelScale) / PixelScale;
      if PaneVisuals[I] is TControl then
      begin
        if ASplit.Orientation = poHorizontal then
        begin
          if not SameValue(TControl(PaneVisuals[I]).Width, NewSize, 0.01) then
            TControl(PaneVisuals[I]).Width := NewSize;
        end
        else if not SameValue(TControl(PaneVisuals[I]).Height,
          NewSize, 0.01) then
          TControl(PaneVisuals[I]).Height := NewSize;
      end;
    end;
  finally
    PaneVisuals.Free;
  end;
end;

procedure TnbDockingPaneHost.HandleSplitterMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Splitter: TSplitter;
  Info: TSplitterInfo;
begin
  if Button <> TMouseButton.mbLeft then Exit;
  if not (Sender is TSplitter) then Exit;
  Splitter := TSplitter(Sender);
  if not (Splitter.TagObject is TSplitterInfo) then Exit;
  Info := TSplitterInfo(Splitter.TagObject);
  if not (Splitter.Parent is TLayout) then Exit;
  RecalcSplitProportions(Info.Split, TLayout(Splitter.Parent));
end;

procedure TnbDockingPaneHost.RecalcSplitProportions(ASplit: TPaneSplit;
  AContainer: TLayout);
var
  I, ChildIdx: Integer;
  TotalSize, TotalSplitterSize, EffectiveSize: Single;
  Sizes: TArray<Single>;
  Obj: TFmxObject;
begin
  if ASplit.Orientation = poHorizontal then
    TotalSize := AContainer.Width
  else
    TotalSize := AContainer.Height;
  TotalSplitterSize := FSplitterSize * CountSplitters(AContainer);
  EffectiveSize := TotalSize - TotalSplitterSize;
  if EffectiveSize <= 0 then Exit;

  SetLength(Sizes, ASplit.ChildCount);
  ChildIdx := 0;
  for I := 0 to AContainer.ChildrenCount - 1 do
  begin
    Obj := AContainer.Children[I];
    if Obj is TSplitter then Continue;
    if (Obj = FBackgroundRect) or (Obj = FRootLayout) then Continue;
    if not (Obj is TControl) then Continue;
    if not ((Obj is TnbDockingPaneContent)
       or ((Obj is TLayout) and (TLayout(Obj).TagObject is TPaneNode))) then
      Continue;
    if ChildIdx >= ASplit.ChildCount then Break;
    if ASplit.Orientation = poHorizontal then
      Sizes[ChildIdx] := TControl(Obj).Width / EffectiveSize
    else
      Sizes[ChildIdx] := TControl(Obj).Height / EffectiveSize;
    Inc(ChildIdx);
  end;

  (* SetSize меняет только пропорции — OnChanged дерева не зовётся,
     rebuild визуала не нужен. *)
  for I := 0 to High(Sizes) do
    ASplit.SetSize(I, Sizes[I]);
end;

end.
