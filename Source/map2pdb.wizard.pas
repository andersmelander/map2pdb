unit map2pdb.wizard;
(*
 * Copyright (c) 2026 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

uses
  System.Classes,
  System.Generics.Collections,
  Vcl.ActnList,
  Vcl.Menus,
  ToolsAPI,
  map2pdb.wizard.settings;

type
  TMap2PdbWizard = class(TNotifierObject, IOTAWizard)
  private
    FMenuRoot: TMenuItem;
    FActions: TObjectList<TAction>;
    // IOTAWizard
    function GetIDString: string;
    function GetName: string;
    function GetState: TWizardState;
    procedure Execute;
  private
    procedure InstallToolsMenu;
    procedure UninstallToolsMenu;
    procedure ClearSubMenu;
    procedure RebuildSubMenu;
    procedure SettingsChanged;
    procedure OptionSetActionUpdate(Sender: TObject);
    procedure OptionSetActionExecute(Sender: TObject);
    procedure ConfigureActionExecute(Sender: TObject);

    function ExecuteOptionSet(const AOptionSet: TMap2PdbOptionSet): Boolean;
    function VerifyProjectOptions(const AProject: IOTAProject; const AOptionSet: TMap2PdbOptionSet;
      const ASourceFilename: string; out ADidBuild: Boolean): Boolean;
    function VerifySourcesUpToDate(const AProject: IOTAProject; const ASourceFilename, ATargetPEFilename: string): Boolean;
    function HasUnsavedProjectModules(const AProject: IOTAProject): Boolean;
    procedure SaveModifiedProjectModules(const AProject: IOTAProject);
    function HasNewerSourceFiles(const AProject: IOTAProject; const AReferenceFile: string): Boolean;
    function BuildProject(const AProject: IOTAProject; ACompileMode: TOTACompileMode): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
  end;

procedure Register;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.IOUtils,
  System.DateUtils,
  Vcl.Controls,
  Vcl.Dialogs,
  DCCStrs,
  amVersionInfo,
  map2pdb.wizard.options,
  map2pdb.wizard.runner;

const
  sWizardID = 'Melander.map2pdb.Wizard';
  sWizardName = 'map2pdb IDE Integration';
  sProductName = 'map2pdb';
  sProductCopyright = 'Copyright '#$00A9' 2026'#13#10'Anders Melander';
  sProductLicense = 'Open Source: MPL 2.0';

  cBtnPrimary = 100;
  cBtnContinue = 101;
  cBtnCancel = 102;

procedure Register;
begin
  RegisterPackageWizard(TMap2PdbWizard.Create);
end;

function GetActiveBuildConfig(const AProject: IOTAProject): IOTABuildConfiguration;
var
  Configs: IOTAProjectOptionsConfigurations;
begin
  Result := nil;
  if (AProject = nil) or (AProject.ProjectOptions = nil) then
    Exit;

  if Supports(AProject.ProjectOptions, IOTAProjectOptionsConfigurations, Configs) then
  begin
    Result := Configs.ActiveConfiguration;
    if (Result <> nil) and (AProject.CurrentPlatform <> '') then
    begin
      var PlatConfig := Result.PlatformConfiguration[AProject.CurrentPlatform];
      if PlatConfig <> nil then
        Result := PlatConfig;
    end;
  end;
end;

function ReadConfigDebugInfoLevel(const AConfig: IOTABuildConfiguration): Integer;
begin
  // Delphi compiler default when DCC_DebugInformation is unset is full debug info (2).
  // Legacy projects may store 'true'/'false'.
  var Raw := Trim(AConfig.GetValue(sDebugInformation, True));
  if Raw = '' then
    Exit(2);
  if SameText(Raw, 'true') then
    Exit(2);
  if SameText(Raw, 'false') then
    Exit(0);
  if not TryStrToInt(Raw, Result) then
    Result := 0;
end;

function ReadConfigInt(const AConfig: IOTABuildConfiguration; const APropName: string; ADefault: Integer = 0): Integer;
begin
  var Raw := Trim(AConfig.GetValue(APropName, True));
  if (Raw = '') or (not TryStrToInt(Raw, Result)) then
    Result := ADefault;
end;

function ReadConfigBool(const AConfig: IOTABuildConfiguration; const APropName: string; ADefault: Boolean = False): Boolean;
begin
  var Raw := Trim(AConfig.GetValue(APropName, True));
  if Raw = '' then
    Exit(ADefault);
  Result := SameText(Raw, 'true') or (Raw = '1');
end;

function PromptThreeWay(const ATitle, AInstruction, AContent, APrimaryCaption, AContinueCaption: string;
  AAllowContinue: Boolean): Integer;
begin
  var Dlg := TTaskDialog.Create(nil);
  try
    Dlg.Caption := ATitle;
    Dlg.Title := AInstruction;
    Dlg.Text := AContent;
    Dlg.MainIcon := tdiWarning;
    Dlg.CommonButtons := [];
    Dlg.Flags := [tfUseCommandLinks, tfAllowDialogCancellation];

    var BtnPrimary := Dlg.Buttons.Add;
    BtnPrimary.Caption := APrimaryCaption;
    BtnPrimary.ModalResult := cBtnPrimary;
    BtnPrimary.Default := True;

    if AAllowContinue then
    begin
      var BtnContinue := Dlg.Buttons.Add;
      BtnContinue.Caption := AContinueCaption;
      BtnContinue.ModalResult := cBtnContinue;
    end;

    var BtnCancel := Dlg.Buttons.Add;
    BtnCancel.Caption := 'Cancel';
    BtnCancel.ModalResult := cBtnCancel;

    if Dlg.Execute then
      Result := Dlg.ModalResult
    else
      Result := cBtnCancel;
  finally
    Dlg.Free;
  end;
end;

{ TMap2PdbWizard }

constructor TMap2PdbWizard.Create;
begin
  inherited Create;
  FActions := TObjectList<TAction>.Create(True);
  RegisterOptions;
  TMap2PdbWizardSettings.OnChange := SettingsChanged;
  InstallToolsMenu;
end;

destructor TMap2PdbWizard.Destroy;
begin
  TMap2PdbWizardSettings.OnChange := nil;
  UninstallToolsMenu;
  UnregisterOptions;
  FreeAndNil(FActions);
  inherited Destroy;
end;

procedure TMap2PdbWizard.Execute;
begin
  // Invoked via Tools -> map2pdb submenu items
end;

function TMap2PdbWizard.GetIDString: string;
begin
  Result := sWizardID;
end;

function TMap2PdbWizard.GetName: string;
begin
  Result := sWizardName;
end;

function TMap2PdbWizard.GetState: TWizardState;
begin
  Result := [wsEnabled];
end;

procedure TMap2PdbWizard.InstallToolsMenu;
var
  NTAServices: INTAServices;
begin
  if not Supports(BorlandIDEServices, INTAServices, NTAServices) then
    Exit;
  if NTAServices.MainMenu = nil then
    Exit;

  var ToolsMenu: TMenuItem := nil;
  for var i := 0 to NTAServices.MainMenu.Items.Count - 1 do
  begin
    if SameText(NTAServices.MainMenu.Items[i].Name, 'ToolsMenu') then
    begin
      ToolsMenu := NTAServices.MainMenu.Items[i];
      Break;
    end;
  end;

  if ToolsMenu = nil then
    Exit;

  FMenuRoot := TMenuItem.Create(nil);
  FMenuRoot.Name := 'Map2PdbWizardMenu';
  FMenuRoot.Caption := 'map2pdb';

  // Position immediately after "Build Tools..." (before the separator preceding Configure Tools).
  var AnchorItem: TMenuItem := nil;
  var InsertAfter := True;
  var InsertIdx := ToolsMenu.Count;

  // 1. Prefer inserting right after "Build Tools..."
  for var i := 0 to ToolsMenu.Count - 1 do
  begin
    var Item := ToolsMenu.Items[i];
    if SameText(Item.Name, 'ToolsBuildToolsItem') or
       SameText(Item.Name, 'ToolsBuildToolsMenuItem') or
       SameText(StripHotkey(Item.Caption), 'Build Tools...') then
    begin
      AnchorItem := Item;
      InsertAfter := True;
      InsertIdx := i + 1;
      Break;
    end;
  end;

  // 2. Fallback: insert right before the separator preceding "Configure Tools..."
  if AnchorItem = nil then
  begin
    for var i := 0 to ToolsMenu.Count - 1 do
    begin
      var Item := ToolsMenu.Items[i];
      if SameText(Item.Name, 'ToolsToolsItem') or
         SameText(StripHotkey(Item.Caption), 'Configure Tools...') then
      begin
        if (i > 0) and (ToolsMenu.Items[i - 1].Caption = '-') then
        begin
          AnchorItem := ToolsMenu.Items[i - 1];
          InsertAfter := False;
          InsertIdx := i - 1;
        end else
        begin
          AnchorItem := Item;
          InsertAfter := False;
          InsertIdx := i;
        end;
        Break;
      end;
    end;
  end;

  // 3. Final fallback: before "Options..."
  if AnchorItem = nil then
  begin
    for var i := 0 to ToolsMenu.Count - 1 do
    begin
      if SameText(ToolsMenu.Items[i].Name, 'ToolsOptionsItem') then
      begin
        AnchorItem := ToolsMenu.Items[i];
        InsertAfter := False;
        InsertIdx := i;
        Break;
      end;
    end;
  end;

  if (AnchorItem <> nil) and (AnchorItem.Name <> '') then
    NTAServices.AddActionMenu(AnchorItem.Name, nil, FMenuRoot, InsertAfter, False)
  else
    ToolsMenu.Insert(InsertIdx, FMenuRoot);

  RebuildSubMenu;
end;

procedure TMap2PdbWizard.ClearSubMenu;
begin
  if FMenuRoot <> nil then
    FMenuRoot.Clear;

  if FActions <> nil then
  begin
    for var Action in FActions do
      Action.ActionList := nil;
    FActions.Clear;
  end;
end;

procedure TMap2PdbWizard.UninstallToolsMenu;
begin
  ClearSubMenu;
  if FMenuRoot <> nil then
  begin
    if FMenuRoot.Parent <> nil then
      FMenuRoot.Parent.Remove(FMenuRoot);
    FreeAndNil(FMenuRoot);
  end;
end;

procedure TMap2PdbWizard.SettingsChanged;
begin
  RebuildSubMenu;
end;

procedure TMap2PdbWizard.RebuildSubMenu;
var
  NTAServices: INTAServices;
begin
  if FMenuRoot = nil then
    Exit;

  ClearSubMenu;

  if not Supports(BorlandIDEServices, INTAServices, NTAServices) then
    Exit;

  for var i := 0 to TMap2PdbWizardSettings.OptionSets.Count - 1 do
  begin
    var OptSet := TMap2PdbWizardSettings.OptionSets[i];

    var Action := TAction.Create(nil);
    Action.Name := Format('Map2PdbOptionSetAction%d', [i]);
    Action.Category := 'map2pdb';
    Action.Caption := OptSet.Name;
    Action.Tag := i;
    Action.OnUpdate := OptionSetActionUpdate;
    Action.OnExecute := OptionSetActionExecute;
    FActions.Add(Action);

    var Item := TMenuItem.Create(FMenuRoot);
    Item.Name := Format('Map2PdbOptionSetMenuItem%d', [i]);
    Item.Caption := OptSet.Name;
    Item.Action := Action;
    NTAServices.AddActionMenu(FMenuRoot.Name, Action, Item, True, True);
  end;

  if FMenuRoot.Count > 0 then
  begin
    var Sep := TMenuItem.Create(FMenuRoot);
    Sep.Name := 'Map2PdbSeparatorMenuItem';
    Sep.Caption := '-';
    NTAServices.AddActionMenu(FMenuRoot.Name, nil, Sep, True, True);
  end;

  var ConfigAction := TAction.Create(nil);
  ConfigAction.Name := 'Map2PdbConfigureAction';
  ConfigAction.Category := 'map2pdb';
  ConfigAction.Caption := 'Configure...';
  ConfigAction.OnExecute := ConfigureActionExecute;
  FActions.Add(ConfigAction);

  var ConfigItem := TMenuItem.Create(FMenuRoot);
  ConfigItem.Name := 'Map2PdbConfigureMenuItem';
  ConfigItem.Caption := 'Configure...';
  ConfigItem.Action := ConfigAction;
  NTAServices.AddActionMenu(FMenuRoot.Name, ConfigAction, ConfigItem, True, True);
end;

procedure TMap2PdbWizard.OptionSetActionUpdate(Sender: TObject);
begin
  if Sender is TAction then
    TAction(Sender).Enabled := (GetActiveProject <> nil) and (not TMap2PdbRunner.IsBusy);
end;

procedure TMap2PdbWizard.ConfigureActionExecute(Sender: TObject);
var
  Services: IOTAServices;
begin
  if Supports(BorlandIDEServices, IOTAServices, Services) then
    Services.GetEnvironmentOptions.EditOptions('', sMap2PdbOptionsCaption);
end;

procedure TMap2PdbWizard.OptionSetActionExecute(Sender: TObject);
begin
  if not (Sender is TAction) then
    Exit;

  var Idx := TAction(Sender).Tag;
  if (Idx < 0) or (Idx >= TMap2PdbWizardSettings.OptionSets.Count) then
    Exit;

  ExecuteOptionSet(TMap2PdbWizardSettings.OptionSets[Idx]);
end;

function TMap2PdbWizard.HasUnsavedProjectModules(const AProject: IOTAProject): Boolean;
begin
  Result := False;
  if AProject = nil then
    Exit;

  // Check project file itself
  for var i := 0 to AProject.ModuleFileCount - 1 do
  begin
    var Editor := AProject.ModuleFileEditors[i];
    if (Editor <> nil) and Editor.Modified then
      Exit(True);
  end;

  // Check open modules in the IDE belonging to this project
  var ModServices: IOTAModuleServices;
  if not Supports(BorlandIDEServices, IOTAModuleServices, ModServices) then
    Exit;

  for var i := 0 to AProject.GetModuleCount - 1 do
  begin
    var ModInfo := AProject.GetModule(i);
    if (ModInfo = nil) or (ModInfo.FileName = '') then
      Continue;

    var Module := ModServices.FindModule(ModInfo.FileName);
    if Module <> nil then
    begin
      for var j := 0 to Module.ModuleFileCount - 1 do
      begin
        var Editor := Module.ModuleFileEditors[j];
        if (Editor <> nil) and Editor.Modified then
          Exit(True);
      end;
    end;
  end;
end;

procedure TMap2PdbWizard.SaveModifiedProjectModules(const AProject: IOTAProject);
begin
  if AProject = nil then
    Exit;

  for var i := 0 to AProject.ModuleFileCount - 1 do
  begin
    var Editor := AProject.ModuleFileEditors[i];
    if (Editor <> nil) and Editor.Modified then
    begin
      AProject.Save(False, True);
      Break;
    end;
  end;

  var ModServices: IOTAModuleServices;
  if not Supports(BorlandIDEServices, IOTAModuleServices, ModServices) then
    Exit;

  for var i := 0 to AProject.GetModuleCount - 1 do
  begin
    var ModInfo := AProject.GetModule(i);
    if (ModInfo = nil) or (ModInfo.FileName = '') then
      Continue;

    var Module := ModServices.FindModule(ModInfo.FileName);
    if Module <> nil then
    begin
      for var j := 0 to Module.ModuleFileCount - 1 do
      begin
        var Editor := Module.ModuleFileEditors[j];
        if (Editor <> nil) and Editor.Modified then
        begin
          Module.Save(False, True);
          Break;
        end;
      end;
    end;
  end;
end;

function TMap2PdbWizard.HasNewerSourceFiles(const AProject: IOTAProject; const AReferenceFile: string): Boolean;
begin
  Result := False;
  if (AProject = nil) or (not TFile.Exists(AReferenceFile)) then
    Exit(True);

  var RefTime := TFile.GetLastWriteTimeUtc(AReferenceFile);

  // Check project source (.dpr / .dpk)
  if (AProject.FileName <> '') and TFile.Exists(AProject.FileName) then
  begin
    var MainSource := TPath.ChangeExtension(AProject.FileName, '.dpr');
    if not TFile.Exists(MainSource) then
      MainSource := TPath.ChangeExtension(AProject.FileName, '.dpk');
    if TFile.Exists(MainSource) and (TFile.GetLastWriteTimeUtc(MainSource) > RefTime) then
      Exit(True);
  end;

  // Check project modules
  for var i := 0 to AProject.GetModuleCount - 1 do
  begin
    var ModInfo := AProject.GetModule(i);
    if (ModInfo = nil) or (ModInfo.FileName = '') then
      Continue;

    if TFile.Exists(ModInfo.FileName) and (TFile.GetLastWriteTimeUtc(ModInfo.FileName) > RefTime) then
      Exit(True);
  end;
end;

function TMap2PdbWizard.BuildProject(const AProject: IOTAProject; ACompileMode: TOTACompileMode): Boolean;
begin
  Result := False;
  if (AProject = nil) or (AProject.ProjectBuilder = nil) then
    Exit;

  SaveModifiedProjectModules(AProject);
  Result := AProject.ProjectBuilder.BuildProject(ACompileMode, True, True);
end;

function TMap2PdbWizard.VerifyProjectOptions(const AProject: IOTAProject; const AOptionSet: TMap2PdbOptionSet;
  const ASourceFilename: string; out ADidBuild: Boolean): Boolean;
begin
  ADidBuild := False;

  // JDBG is produced externally (e.g. MakeJclDbg); no Delphi compiler switch can generate it directly.
  if AOptionSet.InputFormat = ifJDBG then
    Exit(True);

  var Config := GetActiveBuildConfig(AProject);
  if Config = nil then
    Exit(True);

  var Missing := TStringList.Create;
  try
    var NeedDebugInfo := False;
    var NeedDetailedMap := False;
    var NeedTD32InExe := False;
    var NeedSeparateTds := False;

    var DebugInfoLevel := ReadConfigDebugInfoLevel(Config);
    if DebugInfoLevel < 2 then
    begin
      NeedDebugInfo := True;
      Missing.Add('  '#$2022' Debug information (full line number info)');
    end;

    case AOptionSet.InputFormat of
      ifMAP:
        begin
          if ReadConfigInt(Config, sMapFile, 0) <> 3 then
          begin
            NeedDetailedMap := True;
            Missing.Add('  '#$2022' Detailed MAP file');
          end;
        end;
      ifTD32:
        begin
          if not ReadConfigBool(Config, sDebugInfoInExe, False) then
          begin
            NeedTD32InExe := True;
            Missing.Add('  '#$2022' Include TD32 debug info in binary');
          end;
        end;
      ifTDS:
        begin
          if not ReadConfigBool(Config, sDebugInfoInTds, False) then
          begin
            NeedSeparateTds := True;
            Missing.Add('  '#$2022' Place debug information in separate TDS file');
          end;
        end;
    end;

    if Missing.Count = 0 then
      Exit(True);

    // Full Build is required when Debug Information is newly enabled so all DCUs get line info;
    // Make/relink is sufficient when only a linker/MAP option changed.
    var CompileMode: TOTACompileMode;
    var ActionLabel: string;
    if NeedDebugInfo then
    begin
      CompileMode := cmOTABuild;
      ActionLabel := 'Enable options and Rebuild project';
    end else
    begin
      CompileMode := cmOTAMake;
      ActionLabel := 'Enable options and Compile/Link project';
    end;

    var Content := Format(
      'The active configuration (%s / %s) is missing required options for %s input:'#13#10#13#10'%s',
      [AProject.CurrentConfiguration, AProject.CurrentPlatform, cInputFormatNames[AOptionSet.InputFormat], Missing.Text]);

    var Choice := PromptThreeWay(
      'map2pdb',
      'Project debug options are not configured',
      Content,
      ActionLabel,
      'Continue anyway',
      TFile.Exists(ASourceFilename));

    case Choice of
      cBtnPrimary:
        begin
          if NeedDebugInfo then
            Config.SetValue(sDebugInformation, sDebugInformation_2);
          if NeedDetailedMap then
            Config.SetValue(sMapFile, sMapFile_3);
          if NeedTD32InExe then
            Config.AsBoolean[sDebugInfoInExe] := True;
          if NeedSeparateTds then
            Config.AsBoolean[sDebugInfoInTds] := True;

          if not BuildProject(AProject, CompileMode) then
          begin
            MessageDlg('Project build failed. map2pdb was not executed.', mtError, [mbOK], 0);
            Exit(False);
          end;
          ADidBuild := True;
          Exit(True);
        end;
      cBtnContinue:
        Exit(True);
    else
      Exit(False);
    end;
  finally
    Missing.Free;
  end;
end;

function TMap2PdbWizard.VerifySourcesUpToDate(const AProject: IOTAProject; const ASourceFilename, ATargetPEFilename: string): Boolean;
begin
  var InputExists := TFile.Exists(ASourceFilename);
  var Unsaved := HasUnsavedProjectModules(AProject);
  var Outdated := (not InputExists) or HasNewerSourceFiles(AProject, ASourceFilename) or
    ((not SameText(ASourceFilename, ATargetPEFilename)) and TFile.Exists(ATargetPEFilename) and
      HasNewerSourceFiles(AProject, ATargetPEFilename));

  if (not Unsaved) and (not Outdated) then
    Exit(True);

  var Reason: string;
  if not InputExists then
    Reason := Format('The required input file does not exist yet:'#13#10'%s', [ASourceFilename])
  else if Unsaved then
    Reason := 'One or more project source files have unsaved modifications in the editor.'
  else
    Reason := 'Project source files have been modified since the last compile/link.';

  var Choice := PromptThreeWay(
    'map2pdb',
    'Project needs to be compiled',
    Reason,
    'Save, Compile && Run map2pdb',
    'Run anyway',
    InputExists);

  case Choice of
    cBtnPrimary:
      begin
        if not BuildProject(AProject, cmOTAMake) then
        begin
          MessageDlg('Project compilation failed. map2pdb was not executed.', mtError, [mbOK], 0);
          Exit(False);
        end;
        Result := True;
      end;
    cBtnContinue:
      Result := True;
  else
    Result := False;
  end;
end;

function TMap2PdbWizard.ExecuteOptionSet(const AOptionSet: TMap2PdbOptionSet): Boolean;
begin
  Result := False;
  if TMap2PdbRunner.IsBusy then
    Exit;

  var Project := GetActiveProject;
  if Project = nil then
  begin
    MessageDlg('No active project found.', mtWarning, [mbOK], 0);
    Exit;
  end;

  if Project.ProjectOptions = nil then
  begin
    MessageDlg('Unable to read options for the active project.', mtError, [mbOK], 0);
    Exit;
  end;

  var TargetPE := Project.ProjectOptions.TargetName;
  if TargetPE = '' then
  begin
    MessageDlg('Unable to determine the target binary path for the active project.', mtError, [mbOK], 0);
    Exit;
  end;

  var SourceFilename := TMap2PdbRunner.ResolveSourceFilename(TargetPE, AOptionSet.InputFormat);

  // 1. Verify required compiler/linker options for the configured input format
  var DidBuild := False;
  if not VerifyProjectOptions(Project, AOptionSet, SourceFilename, DidBuild) then
    Exit;

  // 2. If we didn't just build, verify that sources haven't been modified since last compile/link
  if not DidBuild then
  begin
    if not VerifySourcesUpToDate(Project, SourceFilename, TargetPE) then
      Exit;
  end;

  // 3. Re-resolve target & source filenames in case project output changed after build
  TargetPE := Project.ProjectOptions.TargetName;

  // 4. Execute map2pdb asynchronously and stream output to IDE Messages pane
  TMap2PdbRunner.RunAsync(AOptionSet, TargetPE);

  Result := True;
end;

//------------------------------------------------------------------------------
//
//      IDE splash screen
//
//------------------------------------------------------------------------------
type
  SplashInfo = record
  public
    class procedure Initialize; static;
  end;

class procedure SplashInfo.Initialize;
begin
  if SplashScreenServices <> nil then
  begin
    var Title := Format('%s %s', [sProductName, TVersionInfo.FileVersionString(GetModuleName(HInstance))]);
    SplashScreenServices.AddPluginBitmap(Title, HBITMAP(0), False, sProductLicense, '');
  end;
end;

//------------------------------------------------------------------------------
//
//      IDE about box
//
//------------------------------------------------------------------------------
type
  AboutInfo = record
  private
    class var FAboutInfoIndex: Integer;
  public
    class procedure Initialize; static;
    class procedure Finalize; static;
  end;

class procedure AboutInfo.Initialize;
var
  AboutBoxServices: IOTAAboutBoxServices;
begin
  FAboutInfoIndex := -1;

  if Supports(BorlandIDEServices, IOTAAboutBoxServices, AboutBoxServices) then
  begin
    var Title := Format('%s %s', [sProductName, TVersionInfo.FileVersionString(GetModuleName(HInstance))]);
    var Info := Format('%s %s'#13#10#13#10'%s', [sProductName, TVersionInfo.FileVersionString(GetModuleName(HInstance)), sProductCopyright]);
    FAboutInfoIndex := AboutBoxServices.AddPluginInfo(Title, Info, HBITMAP(0), False, sProductLicense, '');
  end;
end;

class procedure AboutInfo.Finalize;
var
  AboutBoxServices: IOTAAboutBoxServices;
begin
  if (FAboutInfoIndex <> -1) and Supports(BorlandIDEServices, IOTAAboutBoxServices, AboutBoxServices) then
  begin
    AboutBoxServices.RemovePluginInfo(FAboutInfoIndex);
    FAboutInfoIndex := -1;
  end;
end;

//------------------------------------------------------------------------------

initialization
  SplashInfo.Initialize;
  AboutInfo.Initialize;

finalization
  AboutInfo.Finalize;

end.
