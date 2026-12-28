unit map2pdb.wizard.settings;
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
  System.JSON;

const
  sRegKeyRoot = '\Software\Melander\map2pdb';
  sRegValueOptionSets = 'OptionSets';
  cDefaultBlockSize = 4096;

type
  TMap2PdbOutputFormat = (ofPDB, ofYAML);
  TMap2PdbInputFormat = (ifMAP, ifTDS, ifTD32, ifJDBG);
  TMap2PdbFilterAction = (faInclude, faExclude);

  TMap2PdbFilter = record
    Action: TMap2PdbFilterAction;
    Name: string;
    Value: string;
    class function Create(AAction: TMap2PdbFilterAction; const AName, AValue: string): TMap2PdbFilter; static;
  end;

  TMap2PdbPresetFilter = record
    Name: string;
    Value: string;
  end;

const
  cOutputFormatNames: array[TMap2PdbOutputFormat] of string = ('PDB', 'YAML');
  cInputFormatNames: array[TMap2PdbInputFormat] of string = ('MAP', 'TDS', 'TD32 (PE)', 'JDBG');
  cInputFormatKeys: array[TMap2PdbInputFormat] of string = ('map', 'tds', 'td32', 'jdbg');
  cFilterActionNames: array[TMap2PdbFilterAction] of string = ('Include', 'Exclude');
  cValidBlockSizes: array[0..5] of Integer = (1024, 2048, 4096, 8192, 16384, 32768);

  cPresetFilters: array[0..6] of TMap2PdbPresetFilter = (
    (Name: 'Code segment';    Value: '0001'),
    (Name: 'DevExpress';      Value: 'dx*;cx*'),
    (Name: 'Data Access';     Value: 'data.*;firedac.*;datasnap.*'),
    (Name: 'VCL';             Value: 'vcl.*'),
    (Name: 'WinAPI';          Value: 'winapi.*'),
    (Name: 'Web and network'; Value: 'soap.*;web.*;id*'),
    (Name: 'TeeChart';        Value: 'vcltee.*')
  );

type
  TMap2PdbOptionSet = class
  private
    FName: string;
    FOutputFormat: TMap2PdbOutputFormat;
    FBind: Boolean;
    FInputFormat: TMap2PdbInputFormat;
    FBlockSize: Integer;
    FVerbose: Boolean;
    FDebug: Boolean;
    FFilters: TList<TMap2PdbFilter>;
  public
    constructor Create;
    destructor Destroy; override;

    function Clone: TMap2PdbOptionSet;
    procedure Assign(ASource: TMap2PdbOptionSet);
    procedure SortFilters;
    function BuildSummary: string;
    function BuildFilterString(AAction: TMap2PdbFilterAction): string;

    function ToJSON: TJSONObject;
    procedure FromJSON(const AObj: TJSONObject);

    property Name: string read FName write FName;
    property OutputFormat: TMap2PdbOutputFormat read FOutputFormat write FOutputFormat;
    property Bind: Boolean read FBind write FBind;
    property InputFormat: TMap2PdbInputFormat read FInputFormat write FInputFormat;
    property BlockSize: Integer read FBlockSize write FBlockSize;
    property Verbose: Boolean read FVerbose write FVerbose;
    property Debug: Boolean read FDebug write FDebug;
    property Filters: TList<TMap2PdbFilter> read FFilters;
  end;

  TMap2PdbSettingsChangeEvent = procedure of object;

  TMap2PdbWizardSettings = class
  private
    class var FOptionSets: TObjectList<TMap2PdbOptionSet>;
    class var FOnChange: TMap2PdbSettingsChangeEvent;
    class procedure PopulateDefaults; static;
  public
    class constructor Create;
    class destructor Destroy;

    class procedure LoadSettings; static;
    class procedure SaveSettings; static;
    class procedure NotifyChanged; static;

    class function IsValidBlockSize(ABlockSize: Integer): Boolean; static;
    class function BlockSizeIndex(ABlockSize: Integer): Integer; static;
    class function TryParseOutputFormat(const AKey: string; out AFormat: TMap2PdbOutputFormat): Boolean; static;
    class function TryParseInputFormat(const AKey: string; out AFormat: TMap2PdbInputFormat): Boolean; static;

    class property OptionSets: TObjectList<TMap2PdbOptionSet> read FOptionSets;
    class property OnChange: TMap2PdbSettingsChangeEvent read FOnChange write FOnChange;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Win.Registry,
  System.Generics.Defaults;

{ TMap2PdbFilter }

class function TMap2PdbFilter.Create(AAction: TMap2PdbFilterAction; const AName, AValue: string): TMap2PdbFilter;
begin
  Result.Action := AAction;
  Result.Name := AName;
  Result.Value := AValue;
end;

{ TMap2PdbOptionSet }

constructor TMap2PdbOptionSet.Create;
begin
  inherited Create;
  FName := 'New Option Set';
  FOutputFormat := ofPDB;
  FBind := True;
  FInputFormat := ifMAP;
  FBlockSize := cDefaultBlockSize;
  FVerbose := False;
  FDebug := False;
  FFilters := TList<TMap2PdbFilter>.Create;
end;

destructor TMap2PdbOptionSet.Destroy;
begin
  FFilters.Free;
  inherited;
end;

procedure TMap2PdbOptionSet.Assign(ASource: TMap2PdbOptionSet);
begin
  if (ASource = nil) or (ASource = Self) then
    Exit;

  FName := ASource.Name;
  FOutputFormat := ASource.OutputFormat;
  FBind := ASource.Bind;
  FInputFormat := ASource.InputFormat;
  FBlockSize := ASource.BlockSize;
  FVerbose := ASource.Verbose;
  FDebug := ASource.Debug;

  FFilters.Clear;
  FFilters.AddRange(ASource.Filters);
end;

function TMap2PdbOptionSet.Clone: TMap2PdbOptionSet;
begin
  Result := TMap2PdbOptionSet.Create;
  Result.Assign(Self);
end;

procedure TMap2PdbOptionSet.SortFilters;
begin
  // Sort Include before Exclude, then by Name (case-insensitive), then Value.
  FFilters.Sort(TComparer<TMap2PdbFilter>.Construct(
    function(const Left, Right: TMap2PdbFilter): Integer
    begin
      Result := Ord(Left.Action) - Ord(Right.Action);
      if Result = 0 then
        Result := CompareText(Left.Name, Right.Name);
      if Result = 0 then
        Result := CompareText(Left.Value, Right.Value);
    end));
end;

function TMap2PdbOptionSet.BuildFilterString(AAction: TMap2PdbFilterAction): string;
begin
  var Parts := TStringList.Create;
  try
    Parts.Delimiter := ';';
    Parts.StrictDelimiter := True;
    for var Filter in FFilters do
    begin
      if (Filter.Action = AAction) and (Trim(Filter.Value) <> '') then
        Parts.Add(Trim(Filter.Value));
    end;
    Result := Parts.DelimitedText;
  finally
    Parts.Free;
  end;
end;

function TMap2PdbOptionSet.BuildSummary: string;
begin
  var Parts := TList<string>.Create;
  try
    Parts.Add(Format('%s -> %s', [cInputFormatNames[FInputFormat], cOutputFormatNames[FOutputFormat]]));

    if (FOutputFormat = ofPDB) and FBind then
      Parts.Add('Bind');

    if FBlockSize <> cDefaultBlockSize then
      Parts.Add(Format('Block %d', [FBlockSize]));

    if FVerbose then
      Parts.Add('Verbose');

    if FDebug then
      Parts.Add('Debug');

    var IncCount := 0;
    var ExcCount := 0;
    for var Filter in FFilters do
      if Filter.Action = faInclude then
        Inc(IncCount)
      else
        Inc(ExcCount);

    if (IncCount > 0) or (ExcCount > 0) then
    begin
      if (IncCount > 0) and (ExcCount > 0) then
        Parts.Add(Format('Filters: +%d/-%d', [IncCount, ExcCount]))
      else if IncCount > 0 then
        Parts.Add(Format('Filters: +%d', [IncCount]))
      else
        Parts.Add(Format('Filters: -%d', [ExcCount]));
    end;

    Result := string.Join(', ', Parts.ToArray);
  finally
    Parts.Free;
  end;
end;

function TMap2PdbOptionSet.ToJSON: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', FName);
  Result.AddPair('outputFormat', cOutputFormatNames[FOutputFormat].ToLower);
  Result.AddPair('bind', TJSONBool.Create(FBind));
  Result.AddPair('inputFormat', cInputFormatKeys[FInputFormat]);
  Result.AddPair('blockSize', TJSONNumber.Create(FBlockSize));
  Result.AddPair('verbose', TJSONBool.Create(FVerbose));
  Result.AddPair('debug', TJSONBool.Create(FDebug));

  var FiltersArr := TJSONArray.Create;
  for var Filter in FFilters do
  begin
    var FilterObj := TJSONObject.Create;
    FilterObj.AddPair('action', cFilterActionNames[Filter.Action].ToLower);
    FilterObj.AddPair('name', Filter.Name);
    FilterObj.AddPair('value', Filter.Value);
    FiltersArr.AddElement(FilterObj);
  end;
  Result.AddPair('filters', FiltersArr);
end;

procedure TMap2PdbOptionSet.FromJSON(const AObj: TJSONObject);
begin
  if AObj = nil then
    Exit;

  FName := AObj.GetValue<string>('name', FName);

  var OutStr := AObj.GetValue<string>('outputFormat', 'pdb');
  if not TMap2PdbWizardSettings.TryParseOutputFormat(OutStr, FOutputFormat) then
    FOutputFormat := ofPDB;

  FBind := AObj.GetValue<Boolean>('bind', True);

  var InStr := AObj.GetValue<string>('inputFormat', 'map');
  if not TMap2PdbWizardSettings.TryParseInputFormat(InStr, FInputFormat) then
    FInputFormat := ifMAP;

  FBlockSize := AObj.GetValue<Integer>('blockSize', cDefaultBlockSize);
  if not TMap2PdbWizardSettings.IsValidBlockSize(FBlockSize) then
    FBlockSize := cDefaultBlockSize;

  FVerbose := AObj.GetValue<Boolean>('verbose', False);
  FDebug := AObj.GetValue<Boolean>('debug', False);

  FFilters.Clear;
  var FiltersVal := AObj.GetValue('filters');
  if FiltersVal is TJSONArray then
  begin
    var FiltersArr := TJSONArray(FiltersVal);
    for var i := 0 to FiltersArr.Count - 1 do
    begin
      if FiltersArr.Items[i] is TJSONObject then
      begin
        var FilterObj := TJSONObject(FiltersArr.Items[i]);
        var ActionStr := FilterObj.GetValue<string>('action', 'include');
        var Action: TMap2PdbFilterAction;
        if SameText(ActionStr, 'exclude') then
          Action := faExclude
        else
          Action := faInclude;

        var FilterName := FilterObj.GetValue<string>('name', '');
        var FilterValue := FilterObj.GetValue<string>('value', '');
        if Trim(FilterValue) <> '' then
          FFilters.Add(TMap2PdbFilter.Create(Action, FilterName, FilterValue));
      end;
    end;
    SortFilters;
  end;
end;

{ TMap2PdbWizardSettings }

class constructor TMap2PdbWizardSettings.Create;
begin
  FOptionSets := TObjectList<TMap2PdbOptionSet>.Create(True);
  LoadSettings;
end;

class destructor TMap2PdbWizardSettings.Destroy;
begin
  FreeAndNil(FOptionSets);
end;

class function TMap2PdbWizardSettings.IsValidBlockSize(ABlockSize: Integer): Boolean;
begin
  Result := BlockSizeIndex(ABlockSize) >= 0;
end;

class function TMap2PdbWizardSettings.BlockSizeIndex(ABlockSize: Integer): Integer;
begin
  for var i := Low(cValidBlockSizes) to High(cValidBlockSizes) do
    if cValidBlockSizes[i] = ABlockSize then
      Exit(i);
  Result := -1;
end;

class function TMap2PdbWizardSettings.TryParseOutputFormat(const AKey: string; out AFormat: TMap2PdbOutputFormat): Boolean;
begin
  if SameText(AKey, 'pdb') then
  begin
    AFormat := ofPDB;
    Exit(True);
  end;
  if SameText(AKey, 'yaml') then
  begin
    AFormat := ofYAML;
    Exit(True);
  end;
  AFormat := ofPDB;
  Result := False;
end;

class function TMap2PdbWizardSettings.TryParseInputFormat(const AKey: string; out AFormat: TMap2PdbInputFormat): Boolean;
begin
  for var Fmt := Low(TMap2PdbInputFormat) to High(TMap2PdbInputFormat) do
    if SameText(AKey, cInputFormatKeys[Fmt]) or SameText(AKey, cInputFormatNames[Fmt]) then
    begin
      AFormat := Fmt;
      Exit(True);
    end;
  AFormat := ifMAP;
  Result := False;
end;

class procedure TMap2PdbWizardSettings.PopulateDefaults;
begin
  FOptionSets.Clear;

  // 1. Default (MAP -> PDB)
  var DefaultSet := TMap2PdbOptionSet.Create;
  DefaultSet.Name := 'Default (MAP -> PDB)';
  DefaultSet.OutputFormat := ofPDB;
  DefaultSet.Bind := True;
  DefaultSet.InputFormat := ifMAP;
  DefaultSet.BlockSize := cDefaultBlockSize;
  FOptionSets.Add(DefaultSet);

  // 2. Code Only (MAP -> PDB, Segment 0001)
  var CodeOnlySet := TMap2PdbOptionSet.Create;
  CodeOnlySet.Name := 'Code Only (MAP -> PDB, Segment 0001)';
  CodeOnlySet.OutputFormat := ofPDB;
  CodeOnlySet.Bind := True;
  CodeOnlySet.InputFormat := ifMAP;
  CodeOnlySet.BlockSize := cDefaultBlockSize;
  CodeOnlySet.Filters.Add(TMap2PdbFilter.Create(faInclude, 'Code segment', '0001'));
  FOptionSets.Add(CodeOnlySet);
end;

class procedure TMap2PdbWizardSettings.LoadSettings;
begin
  FOptionSets.Clear;
  var LoadedFromRegistry := False;

  try
    var Reg := TRegistry.Create(KEY_READ);
    try
      Reg.RootKey := HKEY_CURRENT_USER;
      if Reg.OpenKeyReadOnly(sRegKeyRoot) and Reg.ValueExists(sRegValueOptionSets) then
      begin
        var JsonText := Reg.ReadString(sRegValueOptionSets);
        if JsonText <> '' then
        begin
          var JsonVal := TJSONObject.ParseJSONValue(JsonText);
          try
            if JsonVal is TJSONArray then
            begin
              LoadedFromRegistry := True;
              var Arr := TJSONArray(JsonVal);
              for var i := 0 to Arr.Count - 1 do
              begin
                if Arr.Items[i] is TJSONObject then
                begin
                  var OptSet := TMap2PdbOptionSet.Create;
                  OptSet.FromJSON(TJSONObject(Arr.Items[i]));
                  FOptionSets.Add(OptSet);
                end;
              end;
            end;
          finally
            JsonVal.Free;
          end;
        end;
      end;
    finally
      Reg.Free;
    end;
  except
    // Fall back to defaults if registry read fails
    LoadedFromRegistry := False;
  end;

  if not LoadedFromRegistry then
    PopulateDefaults;
end;

class procedure TMap2PdbWizardSettings.SaveSettings;
begin
  try
    var Arr := TJSONArray.Create;
    try
      for var OptSet in FOptionSets do
        Arr.AddElement(OptSet.ToJSON);

      var Reg := TRegistry.Create(KEY_WRITE);
      try
        Reg.RootKey := HKEY_CURRENT_USER;
        if Reg.OpenKey(sRegKeyRoot, True) then
          Reg.WriteString(sRegValueOptionSets, Arr.ToJSON);
      finally
        Reg.Free;
      end;
    finally
      Arr.Free;
    end;
  except
    // Guard against unexpected registry write failures
  end;

  NotifyChanged;
end;

class procedure TMap2PdbWizardSettings.NotifyChanged;
begin
  if Assigned(FOnChange) then
    FOnChange();
end;

end.
