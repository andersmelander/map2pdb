unit map2pdb.wizard.options;
(*
 * Copyright (c) 2026 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Variants,
  System.Classes,
  System.Generics.Collections,
  System.ImageList,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.ComCtrls,
  Vcl.ImgList,
  Vcl.Buttons,
  ToolsAPI,
  map2pdb.wizard.settings;

type
  TMap2PdbOptionsFrame = class(TFrame)
    GroupBoxOptionSets: TGroupBox;
    PanelOptionSetButtons: TPanel;
    ButtonAddSet: TButton;
    ButtonDuplicateSet: TButton;
    ButtonDeleteSet: TButton;
    ListViewOptionSets: TListView;
    GroupBoxDetails: TGroupBox;
    PanelDetailsTop: TPanel;
    LabelName: TLabel;
    EditName: TEdit;
    LabelOutput: TLabel;
    RadioButtonPDB: TRadioButton;
    RadioButtonYAML: TRadioButton;
    CheckBoxBind: TCheckBox;
    LabelInputFormat: TLabel;
    ComboBoxInputFormat: TComboBox;
    LabelBlockSize: TLabel;
    ComboBoxBlockSize: TComboBox;
    CheckBoxVerbose: TCheckBox;
    CheckBoxDebug: TCheckBox;
    GroupBoxFilters: TGroupBox;
    ListViewFilters: TListView;
    PanelFilterInputs: TPanel;
    LabelFilterName: TLabel;
    ComboBoxFilterName: TComboBox;
    LabelFilterValue: TLabel;
    EditFilterValue: TEdit;
    PanelSpacer: TPanel;
    ImageList: TImageList;
    ButtonFilterInclude: TSpeedButton;
    ButtonFilterExclude: TSpeedButton;
    ButtonFilterDelete: TSpeedButton;
    procedure ButtonAddSetClick(Sender: TObject);
    procedure ButtonDuplicateSetClick(Sender: TObject);
    procedure ButtonDeleteSetClick(Sender: TObject);
    procedure ListViewOptionSetsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure OptionFieldChanged(Sender: TObject);
    procedure ButtonFilterIncludeClick(Sender: TObject);
    procedure ButtonFilterExcludeClick(Sender: TObject);
    procedure ButtonFilterDeleteClick(Sender: TObject);
    procedure ComboBoxFilterNameSelect(Sender: TObject);
    procedure ListViewFiltersSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
  private
    FWorkingSets: TObjectList<TMap2PdbOptionSet>;
    FUpdatingUI: Boolean;
    function SelectedOptionSet: TMap2PdbOptionSet;
    function SelectedOptionSetIndex: Integer;
    procedure PopulateStaticControls;
    procedure RefreshOptionSetsList(ASelectIndex: Integer = -1);
    procedure LoadSelectedOptionSetToUI;
    procedure RefreshSelectedOptionSetRow;
    procedure RefreshFiltersList(ASelectIndex: Integer = -1);
    procedure UpdateDetailControlsEnabled;
    procedure AddFilter(AAction: TMap2PdbFilterAction);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure LoadSettings;
    procedure SaveSettings;
    function ValidateContents: Boolean;
  end;

  TMap2PdbAddInOptions = class(TInterfacedObject, INTAAddInOptions)
  private
    FFrame: TMap2PdbOptionsFrame;
  public
    function GetArea: string;
    function GetCaption: string;
    function GetFrameClass: TCustomFrameClass;
    procedure FrameCreated(AFrame: TCustomFrame);
    procedure DialogClosed(Accepted: Boolean);
    function ValidateContents: Boolean;
    function GetHelpContext: Integer;
    function IncludeInIDEInsight: Boolean;
  end;

const
  sMap2PdbOptionsCaption = 'map2pdb';

procedure RegisterOptions;
procedure UnregisterOptions;

implementation

{$R *.dfm}

var
  AddInOptions: INTAAddInOptions = nil;

{ TMap2PdbOptionsFrame }

constructor TMap2PdbOptionsFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FWorkingSets := TObjectList<TMap2PdbOptionSet>.Create(True);
  PopulateStaticControls;
end;

destructor TMap2PdbOptionsFrame.Destroy;
begin
  FreeAndNil(FWorkingSets);
  inherited;
end;

procedure TMap2PdbOptionsFrame.PopulateStaticControls;
begin
  ComboBoxInputFormat.Items.BeginUpdate;
  try
    ComboBoxInputFormat.Items.Clear;
    for var Fmt := Low(TMap2PdbInputFormat) to High(TMap2PdbInputFormat) do
      ComboBoxInputFormat.Items.Add(cInputFormatNames[Fmt]);
  finally
    ComboBoxInputFormat.Items.EndUpdate;
  end;

  ComboBoxBlockSize.Items.BeginUpdate;
  try
    ComboBoxBlockSize.Items.Clear;
    for var i := Low(cValidBlockSizes) to High(cValidBlockSizes) do
      ComboBoxBlockSize.Items.Add(IntToStr(cValidBlockSizes[i]));
  finally
    ComboBoxBlockSize.Items.EndUpdate;
  end;

  ComboBoxFilterName.Items.BeginUpdate;
  try
    ComboBoxFilterName.Items.Clear;
    for var i := Low(cPresetFilters) to High(cPresetFilters) do
      ComboBoxFilterName.Items.Add(cPresetFilters[i].Name);
  finally
    ComboBoxFilterName.Items.EndUpdate;
  end;
end;

function TMap2PdbOptionsFrame.SelectedOptionSetIndex: Integer;
begin
  if ListViewOptionSets.Selected <> nil then
    Result := ListViewOptionSets.Selected.Index
  else
    Result := -1;
end;

function TMap2PdbOptionsFrame.SelectedOptionSet: TMap2PdbOptionSet;
begin
  var Idx := SelectedOptionSetIndex;
  if (Idx >= 0) and (Idx < FWorkingSets.Count) then
    Result := FWorkingSets[Idx]
  else
    Result := nil;
end;

procedure TMap2PdbOptionsFrame.RefreshOptionSetsList(ASelectIndex: Integer);
begin
  FUpdatingUI := True;
  ListViewOptionSets.Items.BeginUpdate;
  try
    ListViewOptionSets.Items.Clear;
    for var OptSet in FWorkingSets do
    begin
      var Item := ListViewOptionSets.Items.Add;
      Item.Caption := OptSet.Name;
      Item.SubItems.Add(OptSet.BuildSummary);
    end;

    if (ASelectIndex >= 0) and (ASelectIndex < ListViewOptionSets.Items.Count) then
    begin
      ListViewOptionSets.Items[ASelectIndex].Selected := True;
      ListViewOptionSets.Items[ASelectIndex].Focused := True;
      ListViewOptionSets.Items[ASelectIndex].MakeVisible(False);
    end else if ListViewOptionSets.Items.Count > 0 then
    begin
      ListViewOptionSets.Items[0].Selected := True;
      ListViewOptionSets.Items[0].Focused := True;
    end;
  finally
    ListViewOptionSets.Items.EndUpdate;
    FUpdatingUI := False;
  end;

  LoadSelectedOptionSetToUI;
end;

procedure TMap2PdbOptionsFrame.RefreshSelectedOptionSetRow;
begin
  var OptSet := SelectedOptionSet;
  var Item := ListViewOptionSets.Selected;
  if (OptSet = nil) or (Item = nil) then
    Exit;

  Item.Caption := OptSet.Name;
  if Item.SubItems.Count = 0 then
    Item.SubItems.Add(OptSet.BuildSummary)
  else
    Item.SubItems[0] := OptSet.BuildSummary;
end;

procedure TMap2PdbOptionsFrame.UpdateDetailControlsEnabled;
begin
  var HasSelection := SelectedOptionSet <> nil;
  ButtonDuplicateSet.Enabled := HasSelection;
  ButtonDeleteSet.Enabled := HasSelection;

  GroupBoxDetails.Enabled := HasSelection;
  PanelDetailsTop.Enabled := HasSelection;
  GroupBoxFilters.Enabled := HasSelection;

  EditName.Enabled := HasSelection;
  RadioButtonPDB.Enabled := HasSelection;
  RadioButtonYAML.Enabled := HasSelection;
  CheckBoxBind.Enabled := HasSelection and RadioButtonPDB.Checked;
  ComboBoxInputFormat.Enabled := HasSelection;
  ComboBoxBlockSize.Enabled := HasSelection;
  CheckBoxVerbose.Enabled := HasSelection;
  CheckBoxDebug.Enabled := HasSelection;

  ListViewFilters.Enabled := HasSelection;
  ComboBoxFilterName.Enabled := HasSelection;
  EditFilterValue.Enabled := HasSelection;
  ButtonFilterInclude.Enabled := HasSelection;
  ButtonFilterExclude.Enabled := HasSelection;
  ButtonFilterDelete.Enabled := HasSelection and (ListViewFilters.Selected <> nil);
end;

procedure TMap2PdbOptionsFrame.LoadSelectedOptionSetToUI;
begin
  FUpdatingUI := True;
  try
    var OptSet := SelectedOptionSet;
    if OptSet <> nil then
    begin
      EditName.Text := OptSet.Name;
      RadioButtonPDB.Checked := OptSet.OutputFormat = ofPDB;
      RadioButtonYAML.Checked := OptSet.OutputFormat = ofYAML;
      CheckBoxBind.Checked := OptSet.Bind;
      ComboBoxInputFormat.ItemIndex := Ord(OptSet.InputFormat);

      var BlockIdx := TMap2PdbWizardSettings.BlockSizeIndex(OptSet.BlockSize);
      if BlockIdx < 0 then
        BlockIdx := TMap2PdbWizardSettings.BlockSizeIndex(cDefaultBlockSize);
      ComboBoxBlockSize.ItemIndex := BlockIdx;

      CheckBoxVerbose.Checked := OptSet.Verbose;
      CheckBoxDebug.Checked := OptSet.Debug;
    end else
    begin
      EditName.Text := '';
      RadioButtonPDB.Checked := True;
      CheckBoxBind.Checked := True;
      ComboBoxInputFormat.ItemIndex := Ord(ifMAP);
      ComboBoxBlockSize.ItemIndex := TMap2PdbWizardSettings.BlockSizeIndex(cDefaultBlockSize);
      CheckBoxVerbose.Checked := False;
      CheckBoxDebug.Checked := False;
    end;

    ComboBoxFilterName.Text := '';
    EditFilterValue.Text := '';
  finally
    FUpdatingUI := False;
  end;

  RefreshFiltersList;
  UpdateDetailControlsEnabled;
end;

procedure TMap2PdbOptionsFrame.RefreshFiltersList(ASelectIndex: Integer);
begin
  FUpdatingUI := True;
  ListViewFilters.Items.BeginUpdate;
  try
    ListViewFilters.Items.Clear;
    var OptSet := SelectedOptionSet;
    if OptSet <> nil then
    begin
      OptSet.SortFilters;
      for var Filter in OptSet.Filters do
      begin
        var Item := ListViewFilters.Items.Add;
        Item.Caption := cFilterActionNames[Filter.Action];
        Item.SubItems.Add(Filter.Name);
        Item.SubItems.Add(Filter.Value);
      end;

      if (ASelectIndex >= 0) and (ASelectIndex < ListViewFilters.Items.Count) then
      begin
        ListViewFilters.Items[ASelectIndex].Selected := True;
        ListViewFilters.Items[ASelectIndex].Focused := True;
        ListViewFilters.Items[ASelectIndex].MakeVisible(False);
      end;
    end;
  finally
    ListViewFilters.Items.EndUpdate;
    FUpdatingUI := False;
  end;

  UpdateDetailControlsEnabled;
end;

procedure TMap2PdbOptionsFrame.LoadSettings;
begin
  TMap2PdbWizardSettings.LoadSettings;

  FWorkingSets.Clear;
  for var OptSet in TMap2PdbWizardSettings.OptionSets do
    FWorkingSets.Add(OptSet.Clone);

  RefreshOptionSetsList(0);
end;

procedure TMap2PdbOptionsFrame.SaveSettings;
begin
  TMap2PdbWizardSettings.OptionSets.Clear;
  for var OptSet in FWorkingSets do
    TMap2PdbWizardSettings.OptionSets.Add(OptSet.Clone);

  TMap2PdbWizardSettings.SaveSettings;
end;

function TMap2PdbOptionsFrame.ValidateContents: Boolean;
begin
  for var i := 0 to FWorkingSets.Count - 1 do
  begin
    if Trim(FWorkingSets[i].Name) = '' then
    begin
      RefreshOptionSetsList(i);
      MessageDlg('Each option set must have a name.', mtError, [mbOK], 0);
      if EditName.CanFocus then
        EditName.SetFocus;
      Exit(False);
    end;
  end;
  Result := True;
end;

procedure TMap2PdbOptionsFrame.ButtonAddSetClick(Sender: TObject);
begin
  var NewSet := TMap2PdbOptionSet.Create;
  NewSet.Name := Format('Option Set %d', [FWorkingSets.Count + 1]);
  var NewIndex := FWorkingSets.Add(NewSet);
  RefreshOptionSetsList(NewIndex);
  if EditName.CanFocus then
  begin
    EditName.SetFocus;
    EditName.SelectAll;
  end;
end;

procedure TMap2PdbOptionsFrame.ButtonDuplicateSetClick(Sender: TObject);
begin
  var Current := SelectedOptionSet;
  if Current = nil then
    Exit;

  var Copy := Current.Clone;
  Copy.Name := Current.Name + ' (Copy)';
  var NewIndex := FWorkingSets.Add(Copy);
  RefreshOptionSetsList(NewIndex);
  if EditName.CanFocus then
  begin
    EditName.SetFocus;
    EditName.SelectAll;
  end;
end;

procedure TMap2PdbOptionsFrame.ButtonDeleteSetClick(Sender: TObject);
begin
  var Idx := SelectedOptionSetIndex;
  if (Idx < 0) or (Idx >= FWorkingSets.Count) then
    Exit;

  FWorkingSets.Delete(Idx);
  if Idx >= FWorkingSets.Count then
    Idx := FWorkingSets.Count - 1;
  RefreshOptionSetsList(Idx);
end;

procedure TMap2PdbOptionsFrame.ListViewOptionSetsSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if FUpdatingUI then
    Exit;
  LoadSelectedOptionSetToUI;
end;

procedure TMap2PdbOptionsFrame.OptionFieldChanged(Sender: TObject);
begin
  if FUpdatingUI then
    Exit;

  var OptSet := SelectedOptionSet;
  if OptSet = nil then
    Exit;

  OptSet.Name := EditName.Text;

  if RadioButtonYAML.Checked then
    OptSet.OutputFormat := ofYAML
  else
    OptSet.OutputFormat := ofPDB;

  OptSet.Bind := CheckBoxBind.Checked;

  if (ComboBoxInputFormat.ItemIndex >= Ord(Low(TMap2PdbInputFormat))) and
     (ComboBoxInputFormat.ItemIndex <= Ord(High(TMap2PdbInputFormat))) then
    OptSet.InputFormat := TMap2PdbInputFormat(ComboBoxInputFormat.ItemIndex);

  if (ComboBoxBlockSize.ItemIndex >= Low(cValidBlockSizes)) and
     (ComboBoxBlockSize.ItemIndex <= High(cValidBlockSizes)) then
    OptSet.BlockSize := cValidBlockSizes[ComboBoxBlockSize.ItemIndex];

  OptSet.Verbose := CheckBoxVerbose.Checked;
  OptSet.Debug := CheckBoxDebug.Checked;

  CheckBoxBind.Enabled := OptSet.OutputFormat = ofPDB;
  RefreshSelectedOptionSetRow;
end;

procedure TMap2PdbOptionsFrame.ComboBoxFilterNameSelect(Sender: TObject);
begin
  var Idx := ComboBoxFilterName.ItemIndex;
  if (Idx >= Low(cPresetFilters)) and (Idx <= High(cPresetFilters)) then
    EditFilterValue.Text := cPresetFilters[Idx].Value;
end;

procedure TMap2PdbOptionsFrame.AddFilter(AAction: TMap2PdbFilterAction);
begin
  var OptSet := SelectedOptionSet;
  if OptSet = nil then
    Exit;

  var FilterValue := Trim(EditFilterValue.Text);
  if FilterValue = '' then
  begin
    if EditFilterValue.CanFocus then
      EditFilterValue.SetFocus;
    Exit;
  end;

  var FilterName := Trim(ComboBoxFilterName.Text);
  OptSet.Filters.Add(TMap2PdbFilter.Create(AAction, FilterName, FilterValue));
  OptSet.SortFilters;

  // Locate newly added filter to select it
  var NewIdx := -1;
  for var i := 0 to OptSet.Filters.Count - 1 do
    if (OptSet.Filters[i].Action = AAction) and
       SameText(OptSet.Filters[i].Name, FilterName) and
       SameText(OptSet.Filters[i].Value, FilterValue) then
    begin
      NewIdx := i;
      Break;
    end;

  RefreshFiltersList(NewIdx);
  RefreshSelectedOptionSetRow;
end;

procedure TMap2PdbOptionsFrame.ButtonFilterIncludeClick(Sender: TObject);
begin
  AddFilter(faInclude);
end;

procedure TMap2PdbOptionsFrame.ButtonFilterExcludeClick(Sender: TObject);
begin
  AddFilter(faExclude);
end;

procedure TMap2PdbOptionsFrame.ButtonFilterDeleteClick(Sender: TObject);
begin
  var OptSet := SelectedOptionSet;
  if (OptSet = nil) or (ListViewFilters.Selected = nil) then
    Exit;

  var Idx := ListViewFilters.Selected.Index;
  if (Idx >= 0) and (Idx < OptSet.Filters.Count) then
  begin
    OptSet.Filters.Delete(Idx);
    if Idx >= OptSet.Filters.Count then
      Idx := OptSet.Filters.Count - 1;
    RefreshFiltersList(Idx);
    RefreshSelectedOptionSetRow;
  end;
end;

procedure TMap2PdbOptionsFrame.ListViewFiltersSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if FUpdatingUI then
    Exit;

  var OptSet := SelectedOptionSet;
  if Selected and (OptSet <> nil) and (Item <> nil) and (Item.Index >= 0) and (Item.Index < OptSet.Filters.Count) then
  begin
    ComboBoxFilterName.Text := OptSet.Filters[Item.Index].Name;
    EditFilterValue.Text := OptSet.Filters[Item.Index].Value;
  end;
  UpdateDetailControlsEnabled;
end;

{ TMap2PdbAddInOptions }

function TMap2PdbAddInOptions.GetArea: string;
begin
  // Empty string places the page under Tools -> Options -> Third Party
  Result := '';
end;

function TMap2PdbAddInOptions.GetCaption: string;
begin
  Result := sMap2PdbOptionsCaption;
end;

function TMap2PdbAddInOptions.GetFrameClass: TCustomFrameClass;
begin
  Result := TMap2PdbOptionsFrame;
end;

procedure TMap2PdbAddInOptions.FrameCreated(AFrame: TCustomFrame);
begin
  if AFrame is TMap2PdbOptionsFrame then
  begin
    FFrame := TMap2PdbOptionsFrame(AFrame);
    try
      FFrame.LoadSettings;
    except
      // Keep UI responsive even if loading fails
    end;
  end;
end;

procedure TMap2PdbAddInOptions.DialogClosed(Accepted: Boolean);
begin
  if Accepted and (FFrame <> nil) then
  begin
    try
      FFrame.SaveSettings;
    except
      // Guard against unexpected failure during settings persistence
    end;
  end;
  FFrame := nil;
end;

function TMap2PdbAddInOptions.ValidateContents: Boolean;
begin
  if FFrame <> nil then
    Result := FFrame.ValidateContents
  else
    Result := True;
end;

function TMap2PdbAddInOptions.GetHelpContext: Integer;
begin
  Result := 0;
end;

function TMap2PdbAddInOptions.IncludeInIDEInsight: Boolean;
begin
  Result := True;
end;

procedure RegisterOptions;
begin
  try
    var EnvOptions: INTAEnvironmentOptionsServices;
    if Supports(BorlandIDEServices, INTAEnvironmentOptionsServices, EnvOptions) then
      if AddInOptions = nil then
      begin
        AddInOptions := TMap2PdbAddInOptions.Create;
        EnvOptions.RegisterAddInOptions(AddInOptions);
      end;
  except
    AddInOptions := nil;
  end;
end;

procedure UnregisterOptions;
begin
  if AddInOptions = nil then
    Exit;
  try
    var EnvOptions: INTAEnvironmentOptionsServices;
    if Supports(BorlandIDEServices, INTAEnvironmentOptionsServices, EnvOptions) then
    begin
      EnvOptions.UnregisterAddInOptions(AddInOptions);
      AddInOptions := nil;
    end;
  except
    AddInOptions := nil;
  end;
end;

initialization

finalization
  UnregisterOptions;

end.
