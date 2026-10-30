unit debug.info.reader.td32;

(*
 * Copyright (c) 2026 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

{$RTTI EXPLICIT METHODS([]) PROPERTIES([]) FIELDS([])}

uses
  System.Generics.Collections,
  System.Classes,
  System.SysUtils,
  debug.info,
  debug.info.reader;

type
  //
  // TD32 Header / Trailer Signature
  //
  // At the start of a TD32 block:
  //   Signature    = 'FB09', 'FB0A', 'FB0B', or 'FB00'
  //   HeaderOffset = Offset of first TTD32DirHeader from start of TTD32Header
  //
  // At the end of a TDS file or PE file with embedded TD32:
  //   Signature    = 'FB09', 'FB0A', 'FB0B', or 'FB00'
  //   HeaderOffset = Size of the TD32 block (distance backwards from EOF to TTD32Header)
  //
  TTD32Header = packed record
    Signature: array[0..3] of AnsiChar; // 'FB09', 'FB0A', 'FB0B', 'FB00'
    HeaderOffset: Cardinal;             // Offset of first TTD32DirHeader (header) or block size (trailer)
  end;
  PTD32Header = ^TTD32Header;

  //
  // TD32 Subsection Directory Header
  //
  TTD32DirHeader = packed record
    Size: Word;                 // Size of TTD32DirHeader (typically 16)
    EntrySize: Word;            // Size of each TTD32DirEntry (typically 12)
    Count: Cardinal;            // Number of TTD32DirEntry entries
    NextOffset: Cardinal;       // Offset, from start of TTD32Header, to next TTD32DirHeader (0 = none)
    Flags: Cardinal;
    // Array of TTD32DirEntry follows
  end;
  PTD32DirHeader = ^TTD32DirHeader;

  //
  // TD32 Subsection Directory Entry
  //
  TTD32DirEntry = packed record
    Subtype: Word;              // Subsection type (sst* values)
    ModuleIndex: Word;          // Module index (1-based; 0 or $FFFF = global)
    Offset: Cardinal;           // Offset of subsection from start of TTD32Header
    Size: Cardinal;             // Subsection size in bytes
  end;
  PTD32DirEntry = ^TTD32DirEntry;

const
  // TD32 Subsection Types
  sstModule      = $0120;
  sstTypes       = $0121;
  sstPublic      = $0122;
  sstPublicSym   = $0123;
  sstSymbols     = $0124;
  sstAlignSym    = $0125;
  sstSrcLnSeg    = $0126;
  sstSrcModule   = $0127;
  sstLibraries   = $0128;
  sstGlobalSym   = $0129;
  sstGlobalPub   = $012A;
  sstGlobalTypes = $012B;
  sstNames       = $0130;

  // TD32 Symbol Record Kinds
  S_COMPILE   = $0001;
  S_GPROCREF  = $0020;
  S_GDATAREF  = $0021;
  S_LDATA32   = $0201;
  S_GDATA32   = $0202;
  S_PUB32     = $0203;
  S_LPROC32   = $0204;
  S_GPROC32   = $0205;

  // TD32 Segment Flags (TTD32ModuleSegment.Flags)
  TD32_SEG_DATA = $0000;
  TD32_SEG_CODE = $0001;

type
  //
  // sstModule header and segment descriptor
  //
  TTD32ModuleHeader = packed record
    OverlayNum: Word;           // Overlay index.

    LibIndex: Word;             // Index into sstLibraries subsection if this
                                // module was linked from a library.

    SegCount: Word;             // Number of segments this module contributes to.

    DebuggingStyle: array[0..1] of AnsiChar; // e.g. 'VC'

    NameIndex: Cardinal;        // 1-based index into sstNames for module name.
    TimeStamp: Cardinal;        // Time stamp from the OBJ/DCU file.
    Reserved: array[0..2] of Cardinal; // Reserved (typically 0).
    // Followed by SegCount * TTD32ModuleSegment
  end;
  PTD32ModuleHeader = ^TTD32ModuleHeader;

  TTD32ModuleSegment = packed record
    Segment: Word;              // 1-based segment index.

    Flags: Word;                // Logical segment attributes:
                                //   $0000: Data segment
                                //   $0001: Code segment

    Offset: Cardinal;           // Offset of data/code in segment.

    Size: Cardinal;             // Size of data/code in segment.
  end;
  PTD32ModuleSegment = ^TTD32ModuleSegment;

type
  //
  // sstSrcModule structures
  //
  TTD32SrcModuleHeader = packed record
    FileCount: Word;            // Number of source files in this module
    SegCount: Word;             // Number of code segments in this module
    // Followed by:
    //   BaseSrcFile: array[0..FileCount-1] of Cardinal (offsets from sstSrcModule start)
    //   StartEnd:    array[0..SegCount-1] of TTD32StartEnd
    //   SegIndices:  array[0..SegCount-1] of Word
  end;
  PTD32SrcModuleHeader = ^TTD32SrcModuleHeader;

  TTD32SrcFileHeader = packed record
    SegCount: Word;             // Number of segment line tables for this source file
    NameIndex: Cardinal;        // 1-based index into sstNames for source file name
    // Followed by:
    //   BaseSrcLn: array[0..SegCount-1] of Cardinal (offsets from sstSrcModule start)
    //   StartEnd:  array[0..SegCount-1] of TTD32StartEnd
  end;
  PTD32SrcFileHeader = ^TTD32SrcFileHeader;

  TTD32LineTableHeader = packed record
    Segment: Word;              // 1-based segment index
    LineCount: Word;            // Number of offset/line pairs
    // Followed by:
    //   Offsets: array[0..LineCount-1] of Cardinal
    //   Lines:   array[0..LineCount-1] of Word
  end;
  PTD32LineTableHeader = ^TTD32LineTableHeader;

type
  //
  // sstGlobalSym / sstGlobalPub headers
  //
  TTD32GlobalSymHeader = packed record
    SymHash: Word;
    AddrHash: Word;
    CbSymbol: Cardinal;
    CbSymHash: Cardinal;
    CbAddrHash: Cardinal;
    cUDTs: Cardinal;
    cOthers: Cardinal;
    cTotal: Cardinal;
    cNamespaces: Cardinal;
  end;
  PTD32GlobalSymHeader = ^TTD32GlobalSymHeader;

  TTD32GlobalPubHeader = packed record
    SymHash: Word;
    AddrHash: Word;
    CbSymbol: Cardinal;
    CbSymHash: Cardinal;
    CbAddrHash: Cardinal;
  end;
  PTD32GlobalPubHeader = ^TTD32GlobalPubHeader;

  //
  // TD32 Symbol Records (payload immediately after Length: Word; Kind: Word)
  //
  TTD32SymCompile = packed record
    Machine: Byte;
    Language: Byte;
    Flags: Word;
  end;
  PTD32SymCompile = ^TTD32SymCompile;

  TTD32SymGProcRef = packed record
    Unknown1: Cardinal;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    Unknown2: Cardinal;
    Offset: Cardinal;
    Segment: Word;
    Unknown3: Cardinal;
  end;
  PTD32SymGProcRef = ^TTD32SymGProcRef;

  TTD32SymData32 = packed record
    Offset: Cardinal;
    Segment: Word;
    Flags: Word;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    BrowserOffset: Cardinal;
  end;
  PTD32SymData32 = ^TTD32SymData32;

  TTD32SymProc32 = packed record
    Parent: Cardinal;
    End_: Cardinal;
    Next: Cardinal;
    ProcSize: Cardinal;
    DebugStart: Cardinal;
    DebugEnd: Cardinal;
    Offset: Cardinal;
    Segment: Word;
    Flags: Word;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    BrowserOffset: Cardinal;
  end;
  PTD32SymProc32 = ^TTD32SymProc32;

// -----------------------------------------------------------------------------
//
//      TDebugInfoTD32Reader
//
// -----------------------------------------------------------------------------
// Base debug info reader for TD32 (Borland Turbo Debugger 32-bit) format
// -----------------------------------------------------------------------------
type
  TDebugInfoTD32Reader = class(TDebugInfoReader)
  private
    FNames: TArray<string>;
  protected
    class function IsValidTD32Signature(const Sig: array of AnsiChar): Boolean; static;
    class function DecodeTD32Bytes(P: PByte; Len: Integer): string; static;

    function GetName(NameIndex: Cardinal): string;

    procedure LoadNames(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader); virtual;
    procedure LoadModules(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;
    procedure LoadSourceFilesAndLines(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;
    procedure LoadSymbols(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;

    procedure ParseSymbolStream(SymPtr, SymEnd: PByte; DebugInfo: TDebugInfo; var SymCount: Integer); virtual;

    procedure LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo); virtual;
  public
    procedure LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo); override;
  end;


// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------

implementation

uses
  Winapi.Windows,
  System.Math,
  debug.info.reader.map;


// -----------------------------------------------------------------------------
//
//      TDebugInfoTD32Reader
//
// -----------------------------------------------------------------------------
class function TDebugInfoTD32Reader.IsValidTD32Signature(const Sig: array of AnsiChar): Boolean;
begin
  Result := (Length(Sig) >= 4) and
    (Sig[0] = 'F') and (Sig[1] = 'B') and (Sig[2] = '0') and
    (Sig[3] in ['0', '9', 'A', 'B']);
end;

class function TDebugInfoTD32Reader.DecodeTD32Bytes(P: PByte; Len: Integer): string;
var
  Raw: RawByteString;
begin
  if (P = nil) or (Len <= 0) then
    Exit('');

  // Prefer UTF-8 decoding (Delphi 2009+ emits UTF-8 identifiers), falling back
  // to system ANSI code page if invalid UTF-8 sequences are encountered.
  SetString(Raw, PAnsiChar(P), Len);
  Result := UTF8ToUnicodeString(Raw);
  if (Length(Result) = 0) and (Len > 0) then
    Result := string(Raw);
end;

function TDebugInfoTD32Reader.GetName(NameIndex: Cardinal): string;
begin
  // TD32 name indices are 1-based into sstNames
  if (NameIndex > 0) and (NameIndex <= Cardinal(Length(FNames))) then
    Result := FNames[NameIndex - 1]
  else
    Result := '';
end;

procedure TDebugInfoTD32Reader.LoadNames(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader);
begin
  Logger.Info('- Names');
  FNames := nil;

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      Break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        Break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstNames) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(Cardinal)) then
        continue;

      var Ptr := Memory + Entry.Offset;
      var EndPtr := Ptr + Entry.Size;

      var NameCount := PCardinal(Ptr)^;
      Inc(Ptr, SizeOf(Cardinal));

      SetLength(FNames, NameCount);
      var LoadedCount: Cardinal := 0;

      for var n := 0 to NameCount - 1 do
      begin
        if (Ptr >= EndPtr) then
          Break;

        // Each name entry is stored as:
        //   LenByte: Byte (Length mod 256)
        //   Chars:   array of bytes (may contain embedded #0 in compiler-generated metadata)
        //   Term:    #0 byte
        var LenByte := Ptr^;
        Inc(Ptr);

        var StrStart := Ptr;
        var ActualLen: NativeUInt := LenByte;

        if (StrStart + ActualLen < EndPtr) and ((StrStart + ActualLen)^ = 0) then
        begin
          // Standard case (length <= 255): trust LenByte so embedded #0 bytes don't desync
          Ptr := StrStart + ActualLen + 1;
        end else
        begin
          // Long string (> 255 bytes, where LenByte = Length mod 256) or truncated:
          // advance past LenByte until the terminating #0.
          if (StrStart + ActualLen > EndPtr) then
            ActualLen := NativeUInt(EndPtr - StrStart);

          while (StrStart + ActualLen < EndPtr) and ((StrStart + ActualLen)^ <> 0) do
            Inc(ActualLen);

          if (StrStart + ActualLen < EndPtr) then
            Ptr := StrStart + ActualLen + 1
          else
            Ptr := EndPtr;
        end;

        FNames[n] := DecodeTD32Bytes(StrStart, Integer(ActualLen));
        Inc(LoadedCount);
      end;

      if (LoadedCount < NameCount) then
        SetLength(FNames, LoadedCount);

      Logger.Debug('  Loaded %d names from sstNames', [LoadedCount]);
      Exit;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.LoadModules(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Modules');

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      Break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        Break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstModule) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(TTD32ModuleHeader)) then
        continue;

      var ModuleHeader := PTD32ModuleHeader(Memory + Entry.Offset);
      var SegCount := ModuleHeader.SegCount;

      if (SizeOf(TTD32ModuleHeader) + NativeUInt(SegCount) * SizeOf(TTD32ModuleSegment) > Entry.Size) then
      begin
        Logger.Warning('Module[%d] segment array exceeds subsection size', [Entry.ModuleIndex]);
        continue;
      end;

      var ModuleName := GetName(ModuleHeader.NameIndex);
      if (ModuleName = '') then
        ModuleName := Format('Module_%d', [Entry.ModuleIndex]);

      Logger.Debug('  Module[%d]: %s (SegCount: %d)', [Entry.ModuleIndex, ModuleName, SegCount]);

      var pSegment := PTD32ModuleSegment(PByte(ModuleHeader) + SizeOf(TTD32ModuleHeader));
      for var j := 0 to SegCount - 1 do
      begin
        if (pSegment.Segment = 0) then
        begin
          Inc(pSegment);
          continue;
        end;

        var SegmentObj := DebugInfo.Segments.FindByIndex(pSegment.Segment);

        if (SegmentObj = nil) then
        begin
          var SegmentName: string;
          var SegmentClass: TDebugInfoSegmentClass;

          if ((pSegment.Flags and TD32_SEG_CODE) <> 0) then
          begin
            if (pSegment.Segment = 1) then
            begin
              SegmentName := '.text';
              SegmentClass := sctCODE;
            end else
            begin
              SegmentName := Format('.code%d', [pSegment.Segment]);
              SegmentClass := sctICODE;
            end;
          end else
          begin
            SegmentName := Format('SEG%d', [pSegment.Segment]);
            SegmentClass := sctDATA;
          end;

          // Keep Offset = 0 and Size = 0 while loading so CheckOverlap does not
          // trigger before all module sizes are known. Non-overlapping offsets
          // are assigned at the end of LoadDebugInfoFromMemory.
          SegmentObj := DebugInfo.Segments.Add(pSegment.Segment, SegmentName, SegmentClass);
          SegmentObj.Offset := 0;
          SegmentObj.Size := 0;
        end;

        if (pSegment.Size > 0) then
        begin
          var Existing := DebugInfo.Modules.FindOverlap(SegmentObj, pSegment.Offset, pSegment.Size);
          if (Existing <> nil) then
            Logger.Warning('[%d] Modules overlap: %s and %s', [Entry.ModuleIndex, Existing.Name, ModuleName])
          else
            DebugInfo.Modules.Add(ModuleName, SegmentObj, pSegment.Offset, pSegment.Size);
        end;

        Inc(pSegment);
      end;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.LoadSourceFilesAndLines(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Source files and Line numbers');

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      Break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        Break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstSrcModule) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(TTD32SrcModuleHeader)) then
        continue;

      var BasePtr := Memory + Entry.Offset;
      var SrcHeader := PTD32SrcModuleHeader(BasePtr);
      var FileCount := SrcHeader.FileCount;

      if (SizeOf(TTD32SrcModuleHeader) + NativeUInt(FileCount) * SizeOf(Cardinal) > Entry.Size) then
        continue;

      var FileOffsetsPtr := PCardinal(BasePtr + SizeOf(TTD32SrcModuleHeader));

      for var f := 0 to FileCount - 1 do
      begin
        var FileOffset := PCardinal(PByte(FileOffsetsPtr) + NativeUInt(f) * SizeOf(Cardinal))^;
        if (NativeUInt(FileOffset) + SizeOf(TTD32SrcFileHeader) > Entry.Size) then
          continue;

        var FileHeaderPtr := BasePtr + FileOffset;
        var FileHeader := PTD32SrcFileHeader(FileHeaderPtr);
        var FileSegCount := FileHeader.SegCount;

        if (NativeUInt(FileOffset) + SizeOf(TTD32SrcFileHeader) + NativeUInt(FileSegCount) * SizeOf(Cardinal) > Entry.Size) then
          continue;

        var FileName := GetName(FileHeader.NameIndex);
        if (FileName = '') then
          continue;

        Logger.Debug('  Source file[%d]: %s', [f, FileName]);

        var SegOffsetsPtr := PCardinal(FileHeaderPtr + SizeOf(TTD32SrcFileHeader));

        for var s := 0 to FileSegCount - 1 do
        begin
          var SegOffset := PCardinal(PByte(SegOffsetsPtr) + NativeUInt(s) * SizeOf(Cardinal))^;
          if (NativeUInt(SegOffset) + SizeOf(TTD32LineTableHeader) > Entry.Size) then
            continue;

          var LineTablePtr := BasePtr + SegOffset;
          var LineTable := PTD32LineTableHeader(LineTablePtr);

          if (LineTable.Segment = 0) or (LineTable.LineCount = 0) then
            continue;

          // Verify both offset array (Cardinal) and line number array (Word) fit in subsection
          var LineTableBytes := SizeOf(TTD32LineTableHeader) +
            NativeUInt(LineTable.LineCount) * (SizeOf(Cardinal) + SizeOf(Word));
          if (NativeUInt(SegOffset) + LineTableBytes > Entry.Size) then
            continue;

          var SegmentObj := DebugInfo.Segments.FindByIndex(LineTable.Segment);
          if (SegmentObj = nil) then
            continue;

          var OffsetsPtr := PByte(LineTablePtr) + SizeOf(TTD32LineTableHeader);
          var LinesPtr := OffsetsPtr + NativeUInt(LineTable.LineCount) * SizeOf(Cardinal);

          for var l := 0 to LineTable.LineCount - 1 do
          begin
            var AbsOffset := PCardinal(OffsetsPtr + NativeUInt(l) * SizeOf(Cardinal))^;
            var LineNum := PWord(LinesPtr + NativeUInt(l) * SizeOf(Word))^;

            var Module := DebugInfo.Modules.FindByOffset(SegmentObj, AbsOffset);
            if (Module <> nil) then
            begin
              var SourceFile := Module.SourceFiles.Add(FileName);
              var RelOffset := AbsOffset - Module.Offset;
              Module.SourceLines.Add(SourceFile, LineNum, RelOffset);
            end;
          end;
        end;
      end;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.ParseSymbolStream(SymPtr, SymEnd: PByte; DebugInfo: TDebugInfo; var SymCount: Integer);
const
  CV_CFL_80386 = $03;
  CV_CFL_AMD64 = $D0;
begin
  while (SymPtr + 4 <= SymEnd) do
  begin
    var RecordLen := PWord(SymPtr)^;
    if (RecordLen < 2) or (SymPtr + RecordLen + 2 > SymEnd) then
      Break;

    var RecordKind := PWord(SymPtr + 2)^;
    var DataPtr := SymPtr + 4;
    var DataLen := RecordLen - 2;

    var SymName := '';
    var SymSegment: Word := 0;
    var SymOffset: Cardinal := 0;
    var ValidSym := False;

    case RecordKind of
      S_COMPILE:
        begin
          if (DebugInfo.Architecture = IMAGE_FILE_MACHINE_UNKNOWN) and (DataLen >= SizeOf(TTD32SymCompile)) then
          begin
            var CompileRec := PTD32SymCompile(DataPtr);
            case CompileRec.Machine of
              CV_CFL_80386:
                DebugInfo.Architecture := IMAGE_FILE_MACHINE_I386;
              CV_CFL_AMD64:
                DebugInfo.Architecture := IMAGE_FILE_MACHINE_AMD64;
            end;
          end;
        end;

      S_GPROCREF:
        begin
          if (DataLen >= SizeOf(TTD32SymGProcRef)) then
          begin
            var ProcRef := PTD32SymGProcRef(DataPtr);
            SymOffset := ProcRef.Offset;
            SymSegment := ProcRef.Segment;
            SymName := GetName(ProcRef.NameIndex);
            ValidSym := True;
          end;
        end;

      S_LDATA32, S_GDATA32, S_PUB32:
        begin
          if (DataLen >= SizeOf(TTD32SymData32)) then
          begin
            var DataRec := PTD32SymData32(DataPtr);
            SymOffset := DataRec.Offset;
            SymSegment := DataRec.Segment;
            SymName := GetName(DataRec.NameIndex);
            ValidSym := True;
          end;
        end;

      S_LPROC32, S_GPROC32:
        begin
          if (DataLen >= SizeOf(TTD32SymProc32)) then
          begin
            var ProcRec := PTD32SymProc32(DataPtr);
            SymOffset := ProcRec.Offset;
            SymSegment := ProcRec.Segment;
            SymName := GetName(ProcRec.NameIndex);
            ValidSym := True;
          end;
        end;
    end;

    if ValidSym and (SymName <> '') and (SymSegment > 0) then
    begin
      var SegmentObj := DebugInfo.Segments.FindByIndex(SymSegment);
      if (SegmentObj <> nil) then
      begin
        var Module := DebugInfo.Modules.FindByOffset(SegmentObj, SymOffset);
        if (Module <> nil) then
        begin
          SymName := DemangleMapSymbol(Module, SymName);
          if (SymName <> '') then
          begin
            var RelOffset := SymOffset - Module.Offset;
            if (Module.Symbols.Add(SymName, RelOffset) <> nil) then
              Inc(SymCount);
          end;
        end;
      end;
    end;

    Inc(SymPtr, RecordLen + 2);
  end;
end;

procedure TDebugInfoTD32Reader.LoadSymbols(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Symbols');

  var TotalSymCount := 0;

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      Break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        Break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) then
        continue;

      var SymPtr := Memory + Entry.Offset;
      var SymEnd := SymPtr + Entry.Size;
      var SymCount := 0;

      case Entry.Subtype of
        sstAlignSym:
          begin
            // sstAlignSym begins with a 4-byte signature/version before symbol records
            if (Entry.Size > SizeOf(Cardinal)) then
            begin
              Inc(SymPtr, SizeOf(Cardinal));
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstGlobalSym:
          begin
            if (Entry.Size >= SizeOf(TTD32GlobalSymHeader)) then
            begin
              var SymHeader := PTD32GlobalSymHeader(SymPtr);
              Inc(SymPtr, SizeOf(TTD32GlobalSymHeader));
              if (SymHeader.CbSymbol > 0) and (SymPtr + SymHeader.CbSymbol <= SymEnd) then
                SymEnd := SymPtr + SymHeader.CbSymbol;
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstGlobalPub:
          begin
            if (Entry.Size >= SizeOf(TTD32GlobalPubHeader)) then
            begin
              var PubHeader := PTD32GlobalPubHeader(SymPtr);
              Inc(SymPtr, SizeOf(TTD32GlobalPubHeader));
              if (PubHeader.CbSymbol > 0) and (SymPtr + PubHeader.CbSymbol <= SymEnd) then
                SymEnd := SymPtr + PubHeader.CbSymbol;
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstSymbols, sstPublicSym, sstPublic:
          begin
            ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
          end;
      else
        continue;
      end;

      Inc(TotalSymCount, SymCount);
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;

  Logger.Debug('  Loaded %d symbols total', [TotalSymCount]);

  for var Module in DebugInfo.Modules do
    Module.Symbols.CalculateSizes;
end;

procedure TDebugInfoTD32Reader.LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo);
begin
  if (Memory = nil) or (Size < SizeOf(TTD32Header) + SizeOf(TTD32DirHeader)) then
    raise EDebugInfo.Create('Invalid TD32/TDS image: buffer too small');

  var BasePtr: PByte := Memory;
  var BaseSize: NativeUInt := NativeUInt(Size);
  var DirHeader: PTD32DirHeader := nil;

  // 1. Check offset 0 for TD32 header signature ('FB09', 'FB0A', 'FB0B', 'FB00')
  var Header := PTD32Header(BasePtr);
  if IsValidTD32Signature(Header.Signature) then
  begin
    var HeaderOffset: NativeUInt := Header.HeaderOffset;
    if (HeaderOffset >= SizeOf(TTD32Header)) and (HeaderOffset + SizeOf(TTD32DirHeader) <= BaseSize) then
      DirHeader := PTD32DirHeader(BasePtr + HeaderOffset);
  end;

  // 2. If not at offset 0, check the 8-byte TD32 EOF trailer (used by embedded
  //    TD32 in PE files and also present at the end of standalone TDS files).
  if (DirHeader = nil) then
  begin
    var Trailer := PTD32Header(Memory + NativeUInt(Size) - SizeOf(TTD32Header));
    if IsValidTD32Signature(Trailer.Signature) then
    begin
      var BlockSize: NativeUInt := Trailer.HeaderOffset;
      if (BlockSize >= SizeOf(TTD32Header) + SizeOf(TTD32DirHeader)) and (BlockSize <= NativeUInt(Size)) then
      begin
        var CandidateBase := Memory + (NativeUInt(Size) - BlockSize);
        var CandidateHeader := PTD32Header(CandidateBase);
        if IsValidTD32Signature(CandidateHeader.Signature) then
        begin
          var HeaderOffset: NativeUInt := CandidateHeader.HeaderOffset;
          if (HeaderOffset >= SizeOf(TTD32Header)) and (HeaderOffset + SizeOf(TTD32DirHeader) <= BlockSize) then
          begin
            BasePtr := CandidateBase;
            BaseSize := BlockSize;
            DirHeader := PTD32DirHeader(BasePtr + HeaderOffset);
            Logger.Info('- Located TD32 block via EOF trailer (Offset: $%.8X, Size: $%.8X)',
              [NativeUInt(BasePtr - Memory), BaseSize]);
          end;
        end;
      end;
    end;
  end;

  if (DirHeader = nil) then
  begin
    Logger.Error('Invalid TDS/TD32 signature or header');
    raise EDebugInfo.Create('Invalid TDS/TD32 file format');
  end;

  Logger.Info('Reading TD32/TDS debug info (Directory Entries: %d)', [DirHeader.Count]);

  try
    LoadNames(BasePtr, BaseSize, DirHeader);
    LoadModules(BasePtr, BaseSize, DirHeader, DebugInfo);
    LoadSourceFilesAndLines(BasePtr, BaseSize, DirHeader, DebugInfo);
    LoadSymbols(BasePtr, BaseSize, DirHeader, DebugInfo);
  finally
    FNames := nil;
  end;

  // Recalculate module sizes
  for var Module in DebugInfo.Modules do
    Module.CalculateSize;

  // Assign non-overlapping segment offsets/sizes for synthesized segments
  // (segments pre-populated from PE headers already have non-zero offsets).
  var NextOffset: TDebugInfoOffset := 0;
  for var Segment in DebugInfo.Segments do
  begin
    if (Segment.Offset > 0) or (Segment.Size > 0) then
      NextOffset := Max(NextOffset, Segment.Offset + Segment.Size);
  end;

  for var Segment in DebugInfo.Segments do
  begin
    var MaxSegmentSize := Segment.Size;
    for var Module in DebugInfo.Modules do
      if (Module.Segment = Segment) then
        MaxSegmentSize := Max(MaxSegmentSize, Module.Offset + Module.Size);

    if (MaxSegmentSize = 0) then
      continue;

    if (Segment.Offset = 0) and (Segment.Size = 0) then
    begin
      if (NextOffset > 0) then
        NextOffset := (NextOffset + $0FFF) and (not TDebugInfoOffset($0FFF));
      Segment.Offset := NextOffset;
      Segment.Size := MaxSegmentSize;
      NextOffset := Segment.Offset + Segment.Size;
    end else
    if (MaxSegmentSize > Segment.Size) then
      Segment.Size := MaxSegmentSize;
  end;
end;

procedure TDebugInfoTD32Reader.LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo);
begin
  var OwnedStream: TMemoryStream := nil;
  try
    var MemoryStream: TCustomMemoryStream;

    if (not (Stream is TCustomMemoryStream)) or (Stream.Position <> 0) then
    begin
      OwnedStream := TMemoryStream.Create;
      MemoryStream := OwnedStream;

      MemoryStream.CopyFrom(Stream, Stream.Size - Stream.Position);
      MemoryStream.Position := 0;
    end else
      MemoryStream := TCustomMemoryStream(Stream);

    LoadDebugInfoFromMemory(PByte(MemoryStream.Memory), MemoryStream.Size, DebugInfo);
  finally
    OwnedStream.Free;
  end;
end;

end.
