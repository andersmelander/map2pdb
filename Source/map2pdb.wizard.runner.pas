unit map2pdb.wizard.runner;
(*
 * Copyright (c) 2026 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

uses
  System.SysUtils,
  map2pdb.wizard.settings;

type
  TMap2PdbRunner = class
  private
    class var FBusy: Boolean;
    class function GetSourceFilename(const ATargetPEFilename: string; AInputFormat: TMap2PdbInputFormat): string; static;
    class function GetOutputFilename(const ATargetPEFilename: string; AOutputFormat: TMap2PdbOutputFormat): string; static;
  public
    class function ResolveSourceFilename(const ATargetPEFilename: string; AInputFormat: TMap2PdbInputFormat): string; static;
    class procedure RunAsync(const AOptionSet: TMap2PdbOptionSet; const ATargetPEFilename: string; const AOnComplete: TProc<Boolean> = nil); static;
    class property IsBusy: Boolean read FBusy;
  end;

implementation

uses
  System.Classes,
  System.Diagnostics,
  System.IOUtils,
  System.Threading,
  ToolsAPI,
  debug.info,
  debug.info.log,
  debug.info.pdb,
  debug.info.pdb.bind,
  debug.info.reader,
  debug.info.reader.map,
  debug.info.reader.jdbg,
  debug.info.reader.tds,
  debug.info.reader.pe,
  debug.info.writer,
  debug.info.writer.pdb,
  debug.info.writer.yaml,
  debug.info.utilities;

const
  sMessageGroupName = 'map2pdb';

function GetOrCreateMessageGroup(const AMsgServices: IOTAMessageServices): IOTAMessageGroup;
begin
  Result := AMsgServices.GetGroup(sMessageGroupName);
  if Result = nil then
    Result := AMsgServices.AddMessageGroup(sMessageGroupName);
end;

procedure PostIDEMessage(const AMsg: string; IsTitle: Boolean = False);
begin
  var MsgText := AMsg;
  var TitleFlag := IsTitle;
  TThread.Queue(nil,
    procedure
    var
      MsgServices: IOTAMessageServices;
    begin
      if Supports(BorlandIDEServices, IOTAMessageServices, MsgServices) then
      begin
        var Group := GetOrCreateMessageGroup(MsgServices);
        if TitleFlag then
          MsgServices.AddTitleMessage(MsgText, Group)
        else
        begin
          var LineRef: Pointer := nil;
          MsgServices.AddToolMessage('', MsgText, '', 0, 0, nil, LineRef, Group);
        end;
      end;
    end);
end;

type
  EMap2PdbFatalError = class(Exception);

  TDebugInfoIDELogger = class(TInterfacedObject, IDebugInfoLogger)
  protected
    // IDebugInfoLogger
    procedure Log(Category: TDebugInfoLogCategory; LogModule: TDebugInfoLogModule; const Msg: string);
  public
    class function New: IDebugInfoLogger;
  end;

procedure TDebugInfoIDELogger.Log(Category: TDebugInfoLogCategory; LogModule: TDebugInfoLogModule; const Msg: string);
const
  sLogCategory: array[TDebugInfoLogCategory] of string = ('[Debug] ', '', '[Warning] ', '[Error] ', '[Fatal] ');
begin
  if (Category >= DebugInfoLogLevel) then
    PostIDEMessage(Format('%s%s', [sLogCategory[Category], Msg]));

  if (Category = lcFatal) then
    raise EMap2PdbFatalError.Create(Msg);
end;

class function TDebugInfoIDELogger.New: IDebugInfoLogger;
begin
  Result := TDebugInfoIDELogger.Create;
end;

function FormatElapsedTime(ms: Int64): string;
const
  MillisecondsPerSecond = 1000;
  MillisecondsPerMinute = 60 * Int64(MillisecondsPerSecond);
  MillisecondsPerHour = 60 * Int64(MillisecondsPerMinute);
begin
  Result := Format('Elapsed time: %.2d:%.2d:%.2d.%.3d', [
    (ms div MillisecondsPerHour) mod 24,
    (ms div MillisecondsPerMinute) mod 60,
    (ms div MillisecondsPerSecond) mod 60,
    (ms mod MillisecondsPerSecond)]);
end;

{ TMap2PdbRunner }

class function TMap2PdbRunner.GetSourceFilename(const ATargetPEFilename: string; AInputFormat: TMap2PdbInputFormat): string;
begin
  case AInputFormat of
    ifMAP:  Result := TPath.ChangeExtension(ATargetPEFilename, '.map');
    ifTDS:  Result := TPath.ChangeExtension(ATargetPEFilename, '.tds');
    ifTD32: Result := ATargetPEFilename;
    ifJDBG: Result := TPath.ChangeExtension(ATargetPEFilename, '.jdbg');
  else
    Result := TPath.ChangeExtension(ATargetPEFilename, '.map');
  end;
end;

class function TMap2PdbRunner.GetOutputFilename(const ATargetPEFilename: string; AOutputFormat: TMap2PdbOutputFormat): string;
begin
  case AOutputFormat of
    ofPDB:  Result := TPath.ChangeExtension(ATargetPEFilename, '.pdb');
    ofYAML: Result := TPath.ChangeExtension(ATargetPEFilename, '.yaml');
  else
    Result := TPath.ChangeExtension(ATargetPEFilename, '.pdb');
  end;
end;

class function TMap2PdbRunner.ResolveSourceFilename(const ATargetPEFilename: string; AInputFormat: TMap2PdbInputFormat): string;
begin
  Result := GetSourceFilename(ATargetPEFilename, AInputFormat);
end;

class procedure TMap2PdbRunner.RunAsync(const AOptionSet: TMap2PdbOptionSet; const ATargetPEFilename: string; const AOnComplete: TProc<Boolean>);
begin
  if FBusy or (AOptionSet = nil) then
    Exit;

  FBusy := True;

  // Prepare the IDE Messages pane on the main thread before spawning the worker.
  var MsgServices: IOTAMessageServices;
  if Supports(BorlandIDEServices, IOTAMessageServices, MsgServices) then
  begin
    var Group := GetOrCreateMessageGroup(MsgServices);
    MsgServices.ClearMessageGroup(Group);
    MsgServices.ShowMessageView(Group);
    MsgServices.AddTitleMessage(Format('map2pdb [%s] - %s', [AOptionSet.Name, ATargetPEFilename]), Group);
  end;

  // Clone settings so concurrent edits in Options cannot affect the running job.
  var OptionsCopy := AOptionSet.Clone;
  var PEFilename := ATargetPEFilename;

  TTask.Run(
    procedure
    var
      Success: Boolean;
    begin
      Success := False;
      var Stopwatch := TStopwatch.StartNew;
      var PrevLogger := RegisterDebugInfoLogger(TDebugInfoIDELogger.New);
      var PrevLogLevel := DebugInfoLogLevel;
      try
        try
          var Logger := RegisterDebugInfoModuleLogger('wizard');

          if OptionsCopy.Debug then
            SetDebugInfoLogLevel(lcDebug)
          else if OptionsCopy.Verbose then
            SetDebugInfoLogLevel(lcInfo)
          else
            SetDebugInfoLogLevel(lcWarning);

          var SourceFilename := GetSourceFilename(PEFilename, OptionsCopy.InputFormat);
          var TargetFilename := GetOutputFilename(PEFilename, OptionsCopy.OutputFormat);
          var DoBind := (OptionsCopy.OutputFormat = ofPDB) and OptionsCopy.Bind;

          PostIDEMessage(Format('Input (%s): %s', [cInputFormatNames[OptionsCopy.InputFormat], SourceFilename]));
          PostIDEMessage(Format('Output (%s): %s', [cOutputFormatNames[OptionsCopy.OutputFormat], TargetFilename]));

          if not TFile.Exists(SourceFilename) then
            raise EDebugInfo.CreateFmt('Input file not found: %s', [SourceFilename]);

          if DoBind then
          begin
            PdbBuildSignature := TGUID.NewGuid;
            Logger.Info('Constructed a new PDB GUID: %s', [PdbBuildSignature.ToString]);
          end;

          var DebugInfo := TDebugInfo.Create;
          try
            // Read source debug info
            var ReaderClass: TDebugInfoReaderClass;
            case OptionsCopy.InputFormat of
              ifMAP:  ReaderClass := TDebugInfoMapReader;
              ifTDS:  ReaderClass := TDebugInfoTdsReader;
              ifTD32: ReaderClass := TDebugInfoPeReader;
              ifJDBG: ReaderClass := TDebugInfoJdbgReader;
            else
              ReaderClass := TDebugInfoMapReader;
            end;

            var Reader := ReaderClass.Create;
            try
              Reader.LoadFromFile(SourceFilename, DebugInfo);
            finally
              Reader.Free;
            end;

            // Apply include filters first, then exclude filters
            var IncludeFilter := OptionsCopy.BuildFilterString(faInclude);
            if IncludeFilter <> '' then
            begin
              PostIDEMessage(Format('Applying include filter: %s', [IncludeFilter]));
              FilterModules(DebugInfo, IncludeFilter, True, Logger);
            end;

            var ExcludeFilter := OptionsCopy.BuildFilterString(faExclude);
            if ExcludeFilter <> '' then
            begin
              PostIDEMessage(Format('Applying exclude filter: %s', [ExcludeFilter]));
              FilterModules(DebugInfo, ExcludeFilter, False, Logger);
            end;

            // Always report summary counts to the IDE output pane
            var SymbolCount := 0;
            var LineCount := 0;
            for var Module in DebugInfo.Modules do
            begin
              Inc(SymbolCount, Module.Symbols.Count);
              Inc(LineCount, Module.SourceLines.Count);
            end;
            PostIDEMessage(Format('Collected %.0n modules, %.0n symbols, %.0n lines, %.0n source files',
              [DebugInfo.Modules.Count * 1.0, SymbolCount * 1.0, LineCount * 1.0, DebugInfo.SourceFiles.Count * 1.0]));

            // Optional post-import validation
            if OptionsCopy.Debug then
              PostImportValidation(DebugInfo, Logger);

            // Write output file
            var WriterClass: TDebugInfoWriterClass;
            case OptionsCopy.OutputFormat of
              ofPDB:  WriterClass := TDebugInfoPdbWriter;
              ofYAML: WriterClass := TDebugInfoYamlWriter;
            else
              WriterClass := TDebugInfoPdbWriter;
            end;

            var Writer := WriterClass.Create(OptionsCopy.BlockSize);
            try
              Writer.SaveToFile(TargetFilename, DebugInfo);
            finally
              Writer.Free;
            end;
          finally
            DebugInfo.Free;
          end;

          // Bind PE file to PDB
          if DoBind then
          begin
            if not TFile.Exists(PEFilename) then
              raise EDebugInfo.CreateFmt('PE binary not found for binding: %s', [PEFilename]);

            PostIDEMessage(Format('Binding %s -> %s', [ExtractFileName(PEFilename), ExtractFileName(TargetFilename)]));
            PatchPE(PEFilename, TargetFilename);
          end;

          Success := True;
          PostIDEMessage(Format('Done. %s', [FormatElapsedTime(Stopwatch.ElapsedMilliseconds)]), True);
        except
          on E: EMap2PdbFatalError do
            PostIDEMessage(Format('Failed. %s', [FormatElapsedTime(Stopwatch.ElapsedMilliseconds)]), True);
          on E: EAbort do
            PostIDEMessage(Format('Aborted. %s', [FormatElapsedTime(Stopwatch.ElapsedMilliseconds)]), True);
          on E: Exception do
          begin
            PostIDEMessage(Format('[Error] %s: %s', [E.ClassName, E.Message]));
            PostIDEMessage(Format('Failed. %s', [FormatElapsedTime(Stopwatch.ElapsedMilliseconds)]), True);
          end;
        end;
      finally
        SetDebugInfoLogLevel(PrevLogLevel);
        RegisterDebugInfoLogger(PrevLogger);
        OptionsCopy.Free;

        var FinalSuccess := Success;
        TThread.Queue(nil,
          procedure
          begin
            FBusy := False;
            if Assigned(AOnComplete) then
              AOnComplete(FinalSuccess);
          end);
      end;
    end);
end;

end.
