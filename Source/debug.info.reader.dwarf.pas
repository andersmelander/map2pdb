unit debug.info.reader.dwarf;

(*
 * Copyright (c) 2021 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

{$RTTI EXPLICIT METHODS([]) PROPERTIES([]) FIELDS([])}

uses
  Generics.Collections,
  System.Classes,
  System.SysUtils,
  debug.info,
  debug.info.reader;

type
  // -----------------------------------------------------------------------------
  //
  //      TDebugInfoDwarfReader
  //
  // -----------------------------------------------------------------------------
  // Debug info reader for DWARF 2/3/4/5 line and symbol information embedded in
  // PE executables (e.g. FPC, MinGW/GCC, Clang, C++Builder Win64).
  // -----------------------------------------------------------------------------
  TDebugInfoDwarfReader = class(TDebugInfoReader)
  protected
    class function ReadULEB128(var P: PByte; EndPtr: PByte): UInt64; static;
    class function ReadSLEB128(var P: PByte; EndPtr: PByte): Int64; static;
    class function ReadString(var P: PByte; EndPtr: PByte): string; static;
    class function ReadStringAt(Ptr: PByte; EndPtr: PByte): string; static;
    class function ReadUnitLength(var P: PByte; EndPtr: PByte; out UnitLength: UInt64; out IsDwarf64: Boolean): Boolean; static;
    class function ReadOffset(var P: PByte; EndPtr: PByte; IsDwarf64: Boolean; out Value: UInt64): Boolean; static;

    class function ResolveAddress(Va, ImageBase: UInt64; DebugInfo: TDebugInfo; out Segment: TDebugInfoSegment; out SegRelOffset: TDebugInfoOffset): Boolean; static;
    class function FindOrCreateModule(DebugInfo: TDebugInfo; Segment: TDebugInfoSegment; SegRelOffset, Size: TDebugInfoOffset; const PreferredName: string; FallbackModule: TDebugInfoModule): TDebugInfoModule; static;

    procedure ParseDebugLine(SectionPtr: PByte; SectionSize: Cardinal; StrPtr: PByte; StrSize: Cardinal; LineStrPtr: PByte; LineStrSize: Cardinal; ImageBase: UInt64; DebugInfo: TDebugInfo); virtual;
    procedure ParseDebugInfoAndAbbrev(InfoPtr: PByte; InfoSize: Cardinal; AbbrevPtr: PByte; AbbrevSize: Cardinal; StrPtr: PByte; StrSize: Cardinal; LineStrPtr: PByte; LineStrSize: Cardinal; ImageBase: UInt64; DebugInfo: TDebugInfo); virtual;
    procedure LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo); virtual;
  public
    procedure LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo); override;
    procedure LoadFromSections(
      DebugLinePtr: PByte; DebugLineSize: Cardinal;
      DebugInfoPtr: PByte; DebugInfoSize: Cardinal;
      DebugAbbrevPtr: PByte; DebugAbbrevSize: Cardinal;
      DebugStrPtr: PByte; DebugStrSize: Cardinal;
      ImageBase: UInt64; DebugInfo: TDebugInfo;
      DebugLineStrPtr: PByte = nil; DebugLineStrSize: Cardinal = 0); virtual;
  end;

implementation

uses
  WinApi.Windows,
  System.Math,
  System.IOUtils,
  debug.info.reader.map;

const
  // Line number standard opcodes
  DW_LNS_extended_op        = 0;
  DW_LNS_copy               = 1;
  DW_LNS_advance_pc         = 2;
  DW_LNS_advance_line       = 3;
  DW_LNS_set_file           = 4;
  DW_LNS_set_column         = 5;
  DW_LNS_negate_stmt        = 6;
  DW_LNS_set_basic_block    = 7;
  DW_LNS_const_add_pc       = 8;
  DW_LNS_fixed_advance_pc   = 9;
  DW_LNS_set_prologue_end   = 10;
  DW_LNS_set_epilogue_begin = 11;
  DW_LNS_set_isa            = 12;

  // Line number extended opcodes
  DW_LNE_end_sequence       = 1;
  DW_LNE_set_address        = 2;
  DW_LNE_define_file        = 3;
  DW_LNE_set_discriminator  = 4;

  // DWARF v5 line number content type codes
  DW_LNCT_path              = 1;
  DW_LNCT_directory_index   = 2;

  // DWARF v5 unit header types
  DW_UT_compile             = $01;
  DW_UT_type                = $02;
  DW_UT_partial             = $03;
  DW_UT_skeleton            = $04;
  DW_UT_split_compile       = $05;
  DW_UT_split_type          = $06;

  // DWARF tags
  DW_TAG_compile_unit       = $11;
  DW_TAG_subprogram         = $2E;

  // DWARF attributes
  DW_AT_name                = $03;
  DW_AT_low_pc              = $11;
  DW_AT_high_pc             = $12;
  DW_AT_linkage_name        = $6E;
  DW_AT_MIPS_linkage_name   = $2007;

  // DWARF attribute forms (v2-v5)
  DW_FORM_addr              = $01;
  DW_FORM_block2            = $03;
  DW_FORM_block4            = $04;
  DW_FORM_data2             = $05;
  DW_FORM_data4             = $06;
  DW_FORM_data8             = $07;
  DW_FORM_string            = $08;
  DW_FORM_block             = $09;
  DW_FORM_block1            = $0A;
  DW_FORM_data1             = $0B;
  DW_FORM_flag              = $0C;
  DW_FORM_sdata             = $0D;
  DW_FORM_strp              = $0E;
  DW_FORM_udata             = $0F;
  DW_FORM_ref_addr          = $10;
  DW_FORM_ref1              = $11;
  DW_FORM_ref2              = $12;
  DW_FORM_ref4              = $13;
  DW_FORM_ref8              = $14;
  DW_FORM_ref_udata         = $15;
  DW_FORM_indirect          = $16;
  DW_FORM_sec_offset        = $17;
  DW_FORM_exprloc           = $18;
  DW_FORM_flag_present      = $19;
  DW_FORM_strx              = $1A;
  DW_FORM_addrx             = $1B;
  DW_FORM_ref_sup4          = $1C;
  DW_FORM_strp_sup          = $1D;
  DW_FORM_data16            = $1E;
  DW_FORM_line_strp         = $1F;
  DW_FORM_ref_sig8          = $20;
  DW_FORM_implicit_const    = $21;
  DW_FORM_loclistx          = $22;
  DW_FORM_rnglistx          = $23;
  DW_FORM_ref_sup8          = $24;
  DW_FORM_strx1             = $25;
  DW_FORM_strx2             = $26;
  DW_FORM_strx3             = $27;
  DW_FORM_strx4             = $28;
  DW_FORM_addrx1            = $29;
  DW_FORM_addrx2            = $2A;
  DW_FORM_addrx3            = $2B;
  DW_FORM_addrx4            = $2C;

class function TDebugInfoDwarfReader.ReadStringAt(Ptr: PByte; EndPtr: PByte): string;
var
  Len: NativeInt;
  Raw: UTF8String;
begin
  if (Ptr = nil) or (Ptr >= EndPtr) then
    Exit('');

  Len := 0;
  while (Ptr + Len < EndPtr) and (PByte(Ptr + Len)^ <> 0) do
    Inc(Len);

  if (Len = 0) then
    Exit('');

  SetString(Raw, PAnsiChar(Ptr), Len);
  Result := UTF8ToString(Raw);
end;

class function TDebugInfoDwarfReader.ReadString(var P: PByte; EndPtr: PByte): string;
var
  Len: NativeInt;
  Raw: UTF8String;
begin
  if (P = nil) or (P >= EndPtr) then
    Exit('');

  Len := 0;
  while (P + Len < EndPtr) and (PByte(P + Len)^ <> 0) do
    Inc(Len);

  if (Len > 0) then
  begin
    SetString(Raw, PAnsiChar(P), Len);
    Result := UTF8ToString(Raw);
  end else
    Result := '';

  // Advance past the raw byte length and the null terminator (if within bounds)
  Inc(P, Len);
  if (P < EndPtr) and (P^ = 0) then
    Inc(P);
end;

class function TDebugInfoDwarfReader.ReadULEB128(var P: PByte; EndPtr: PByte): UInt64;
var
  Shift: Integer;
  B: Byte;
begin
  Result := 0;
  Shift := 0;
  while (P < EndPtr) do
  begin
    B := P^;
    Inc(P);
    // Guard shift count against wrap-around on malformed/overlong LEB128
    if (Shift < 64) then
      Result := Result or (UInt64(B and $7F) shl Shift);
    if (B and $80) = 0 then
      Break;
    Inc(Shift, 7);
  end;
end;

class function TDebugInfoDwarfReader.ReadSLEB128(var P: PByte; EndPtr: PByte): Int64;
var
  Shift: Integer;
  B: Byte;
begin
  Result := 0;
  Shift := 0;
  while (P < EndPtr) do
  begin
    B := P^;
    Inc(P);
    if (Shift < 64) then
      Result := Result or (Int64(B and $7F) shl Shift);
    Inc(Shift, 7);
    if (B and $80) = 0 then
    begin
      if (Shift < 64) and ((B and $40) <> 0) then
        Result := Result or (Int64(-1) shl Shift);
      Break;
    end;
  end;
end;

class function TDebugInfoDwarfReader.ReadUnitLength(var P: PByte; EndPtr: PByte; out UnitLength: UInt64; out IsDwarf64: Boolean): Boolean;
begin
  UnitLength := 0;
  IsDwarf64 := False;

  if (P + 4 > EndPtr) then
    Exit(False);

  var InitialLen := PCardinal(P)^;
  Inc(P, 4);

  if (InitialLen = $FFFFFFFF) then
  begin
    // 64-bit DWARF format
    if (P + 8 > EndPtr) then
      Exit(False);
    UnitLength := PUInt64(P)^;
    Inc(P, 8);
    IsDwarf64 := True;
  end
  else if (InitialLen >= $FFFFFFF0) then
    // Reserved initial length values
    Exit(False)
  else
    UnitLength := InitialLen;

  if (UnitLength = 0) or (UnitLength > UInt64(NativeUInt(EndPtr) - NativeUInt(P))) then
    Exit(False);

  Result := True;
end;

class function TDebugInfoDwarfReader.ReadOffset(var P: PByte; EndPtr: PByte; IsDwarf64: Boolean; out Value: UInt64): Boolean;
begin
  Value := 0;
  if IsDwarf64 then
  begin
    if (P + 8 > EndPtr) then
      Exit(False);
    Value := PUInt64(P)^;
    Inc(P, 8);
  end else
  begin
    if (P + 4 > EndPtr) then
      Exit(False);
    Value := PCardinal(P)^;
    Inc(P, 4);
  end;
  Result := True;
end;

class function TDebugInfoDwarfReader.ResolveAddress(Va, ImageBase: UInt64; DebugInfo: TDebugInfo; out Segment: TDebugInfoSegment; out SegRelOffset: TDebugInfoOffset): Boolean;
begin
  Segment := nil;
  SegRelOffset := 0;

  var Rva := Va;
  if (ImageBase > 0) and (Rva >= ImageBase) then
    Dec(Rva, ImageBase);

  if (Rva = 0) then
    Exit(False);

  // Locate the PE segment containing this RVA
  Segment := DebugInfo.Segments.FindByOffset(Rva);
  if (Segment = nil) then
  begin
    if (DebugInfo.Segments.Count = 0) then
    begin
      // Standalone raw DWARF without PE headers: synthesize a default code segment
      Segment := DebugInfo.Segments.Add(1, '.text', sctCODE);
      Segment.Offset := 0;
      Segment.Size := 0;
    end else
      Exit(False);
  end;

  SegRelOffset := Rva - Segment.Offset;
  Result := True;
end;

class function TDebugInfoDwarfReader.FindOrCreateModule(DebugInfo: TDebugInfo; Segment: TDebugInfoSegment; SegRelOffset, Size: TDebugInfoOffset; const PreferredName: string; FallbackModule: TDebugInfoModule): TDebugInfoModule;
begin
  // 1. Exact range match
  Result := DebugInfo.Modules.FindByOffset(Segment, SegRelOffset);
  if (Result <> nil) then
    Exit;

  // 2. Fallback to current CU module if it is in the same segment and starts at or before this offset
  if (FallbackModule <> nil) and (FallbackModule.Segment = Segment) and (SegRelOffset >= FallbackModule.Offset) then
    Exit(FallbackModule);

  // 3. Existing module with the same name in this segment starting at or before this offset
  var ModName := PreferredName;
  if (ModName = '') then
    ModName := Segment.Name;

  var Existing := DebugInfo.Modules.FindByName(ModName, Segment);
  if (Existing <> nil) and (SegRelOffset >= Existing.Offset) then
    Exit(Existing);

  // 4. Create a new module at SegRelOffset (guard against exact-offset collision)
  var ModSize := Size;
  if (ModSize = 0) then
    ModSize := 1;

  var Overlap := DebugInfo.Modules.FindOverlap(Segment, SegRelOffset, ModSize);
  if (Overlap <> nil) and (SegRelOffset >= Overlap.Offset) then
    Exit(Overlap);

  // Ensure no module already exists at the exact same offset
  for var M in DebugInfo.Modules do
    if (M.Segment = Segment) and (M.Offset = SegRelOffset) then
      Exit(M);

  Result := DebugInfo.Modules.Add(ModName, Segment, SegRelOffset, ModSize);
end;

procedure TDebugInfoDwarfReader.ParseDebugLine(SectionPtr: PByte; SectionSize: Cardinal; StrPtr: PByte; StrSize: Cardinal; LineStrPtr: PByte; LineStrSize: Cardinal; ImageBase: UInt64; DebugInfo: TDebugInfo);
type
  TLineFormatEntry = record
    ContentType: UInt64;
    Form: UInt64;
  end;

  procedure ReadV5Entries(var P: PByte; Limit: PByte; IsDwarf64: Boolean; OutPaths: TList<string>; Dirs: TList<string>; IsFileTable: Boolean);
  begin
    if (P >= Limit) then
      Exit;

    var FormatCount := P^;
    Inc(P);

    var Formats: TArray<TLineFormatEntry>;
    SetLength(Formats, FormatCount);
    for var i := 0 to Integer(FormatCount) - 1 do
    begin
      Formats[i].ContentType := ReadULEB128(P, Limit);
      Formats[i].Form := ReadULEB128(P, Limit);
    end;

    var EntryCount := ReadULEB128(P, Limit);
    for var e := 0 to Int64(EntryCount) - 1 do
    begin
      if (P >= Limit) then
        Break;

      var PathVal := '';
      var DirIdx: UInt64 := 0;
      var HasDirIdx := False;

      for var Fmt in Formats do
      begin
        var StrVal := '';
        var NumVal: UInt64 := 0;

        case Fmt.Form of
          DW_FORM_string:
            StrVal := ReadString(P, Limit);
          DW_FORM_strp:
            begin
              var Off: UInt64;
              if not ReadOffset(P, Limit, IsDwarf64, Off) then
                Break;
              if (StrPtr <> nil) and (Off < StrSize) then
                StrVal := ReadStringAt(StrPtr + Off, StrPtr + StrSize);
            end;
          DW_FORM_line_strp:
            begin
              var Off: UInt64;
              if not ReadOffset(P, Limit, IsDwarf64, Off) then
                Break;
              if (LineStrPtr <> nil) and (Off < LineStrSize) then
                StrVal := ReadStringAt(LineStrPtr + Off, LineStrPtr + LineStrSize);
            end;
          DW_FORM_data1:
            if (P + 1 <= Limit) then begin NumVal := P^; Inc(P, 1); end;
          DW_FORM_data2:
            if (P + 2 <= Limit) then begin NumVal := PWord(P)^; Inc(P, 2); end;
          DW_FORM_data4:
            if (P + 4 <= Limit) then begin NumVal := PCardinal(P)^; Inc(P, 4); end;
          DW_FORM_data8:
            if (P + 8 <= Limit) then begin NumVal := PUInt64(P)^; Inc(P, 8); end;
          DW_FORM_data16:
            if (P + 16 <= Limit) then Inc(P, 16) else P := Limit;
          DW_FORM_udata:
            NumVal := ReadULEB128(P, Limit);
          DW_FORM_sdata:
            NumVal := UInt64(ReadSLEB128(P, Limit));
          DW_FORM_block1:
            if (P < Limit) then begin var L := P^; Inc(P); if (P + L <= Limit) then Inc(P, L) else P := Limit; end;
          DW_FORM_block2:
            if (P + 2 <= Limit) then begin var L := PWord(P)^; Inc(P, 2); if (P + L <= Limit) then Inc(P, L) else P := Limit; end;
          DW_FORM_block4:
            if (P + 4 <= Limit) then begin var L := PCardinal(P)^; Inc(P, 4); if (P + L <= Limit) then Inc(P, L) else P := Limit; end;
          DW_FORM_block:
            begin var L := ReadULEB128(P, Limit); if (L <= UInt64(NativeUInt(Limit) - NativeUInt(P))) then Inc(P, L) else P := Limit; end;
        else
          P := Limit;
          Break;
        end;

        if (Fmt.ContentType = DW_LNCT_path) then
          PathVal := StrVal
        else if (Fmt.ContentType = DW_LNCT_directory_index) then
        begin
          DirIdx := NumVal;
          HasDirIdx := True;
        end;
      end;

      if IsFileTable and HasDirIdx and (Dirs <> nil) and (DirIdx < UInt64(Dirs.Count)) and (Dirs[Integer(DirIdx)] <> '') then
        PathVal := TPath.Combine(Dirs[Integer(DirIdx)], PathVal);

      OutPaths.Add(PathVal);
    end;
  end;

  procedure EmitLine(Address: UInt64; LineNumber: Int64; FileIndex: Cardinal; Version: Word; Files: TList<string>);
  begin
    if (LineNumber <= 0) then
      Exit;

    // DWARF v5 file indices are 0-based; DWARF v2-v4 file indices are 1-based
    var CurrentFileName := '';
    if (Version >= 5) then
    begin
      if (FileIndex < Cardinal(Files.Count)) then
        CurrentFileName := Files[FileIndex];
    end else
    begin
      if (FileIndex > 0) and (FileIndex <= Cardinal(Files.Count)) then
        CurrentFileName := Files[FileIndex - 1];
    end;

    if (CurrentFileName = '') then
      Exit;

    var SegmentObj: TDebugInfoSegment;
    var SegRelOffset: TDebugInfoOffset;
    if not ResolveAddress(Address, ImageBase, DebugInfo, SegmentObj, SegRelOffset) then
      Exit;

    var ModName := TPath.GetFileNameWithoutExtension(CurrentFileName);
    var Module := FindOrCreateModule(DebugInfo, SegmentObj, SegRelOffset, 1, ModName, nil);
    if (Module = nil) or (SegRelOffset < Module.Offset) then
      Exit;

    var SourceFile := Module.SourceFiles.Add(CurrentFileName);
    var RelOffset: TDebugInfoOffset := SegRelOffset - Module.Offset;
    Module.SourceLines.Add(SourceFile, Integer(LineNumber), RelOffset);
  end;

var
  Ptr, EndSec: PByte;
begin
  if (SectionPtr = nil) or (SectionSize < 15) then
    Exit;

  Logger.Info('- DWARF line numbers');

  Ptr := SectionPtr;
  EndSec := SectionPtr + SectionSize;

  while (Ptr + 4 <= EndSec) do
  begin
    var UnitLength: UInt64;
    var IsDwarf64: Boolean;
    if not ReadUnitLength(Ptr, EndSec, UnitLength, IsDwarf64) then
      Break;

    var UnitEnd := Ptr + UnitLength;

    if (Ptr + 2 > UnitEnd) then
      Break;
    var Version := PWord(Ptr)^;
    Inc(Ptr, 2);

    if (Version < 2) or (Version > 5) then
    begin
      Ptr := UnitEnd;
      Continue;
    end;

    // DWARF v5 adds address_size and segment_selector_size before header_length
    if (Version >= 5) then
    begin
      if (Ptr + 2 > UnitEnd) then
      begin
        Ptr := UnitEnd;
        Continue;
      end;
      Inc(Ptr, 2);
    end;

    var HeaderLength: UInt64;
    if not ReadOffset(Ptr, UnitEnd, IsDwarf64, HeaderLength) then
    begin
      Ptr := UnitEnd;
      Continue;
    end;

    if (HeaderLength > UInt64(NativeUInt(UnitEnd) - NativeUInt(Ptr))) then
    begin
      Ptr := UnitEnd;
      Continue;
    end;
    var ProgStart := Ptr + HeaderLength;

    // Need at least min_instr_len, [max_ops_per_instr], default_is_stmt, line_base, line_range, opcode_base
    var MinHeaderFields: NativeInt := 5;
    if (Version >= 4) then
      Inc(MinHeaderFields);
    if (Ptr + MinHeaderFields > ProgStart) then
    begin
      Ptr := UnitEnd;
      Continue;
    end;

    var MinInstrLength := Ptr^;
    Inc(Ptr);

    // DWARF v4+ adds maximum_operations_per_instruction before default_is_stmt.
    // Workaround for FPC 3.2.2 -gw4, which writes Version=4 without this field
    // (causing the byte at the DWARF4 opcode_base slot to be 0 = DW_LNS_copy length).
    var MaxOpsPerInstr: Byte := 1;
    var HasMaxOps := (Version >= 4);
    if (Version = 4) and (Ptr + 5 <= ProgStart) and (PByte(Ptr + 4)^ = 0) and (PByte(Ptr + 3)^ >= 10) then
      HasMaxOps := False;

    if HasMaxOps then
    begin
      MaxOpsPerInstr := Ptr^;
      Inc(Ptr);
    end;
    if (MaxOpsPerInstr = 0) then
      MaxOpsPerInstr := 1;

    Inc(Ptr); // default_is_stmt

    var LineBase := ShortInt(Ptr^);
    Inc(Ptr);

    var LineRange := Byte(Ptr^);
    Inc(Ptr);

    var OpcodeBase := Byte(Ptr^);
    Inc(Ptr);

    // Read standard opcode lengths table so unknown standard opcodes can be skipped safely
    var StdOpcodeCount := Max(0, Integer(OpcodeBase) - 1);
    if (Ptr + StdOpcodeCount > ProgStart) then
    begin
      Ptr := UnitEnd;
      Continue;
    end;

    var StdOpcodeLengths: TArray<Byte>;
    SetLength(StdOpcodeLengths, StdOpcodeCount);
    if (StdOpcodeCount > 0) then
    begin
      Move(Ptr^, StdOpcodeLengths[0], StdOpcodeCount);
      Inc(Ptr, StdOpcodeCount);
    end;

    var Dirs := TList<string>.Create;
    try
      var Files := TList<string>.Create;
      try
        if (Version >= 5) then
        begin
          // DWARF v5 directory and file tables
          ReadV5Entries(Ptr, ProgStart, IsDwarf64, Dirs, nil, False);
          ReadV5Entries(Ptr, ProgStart, IsDwarf64, Files, Dirs, True);
        end else
        begin
          // DWARF v2-v4 null-terminated include directories
          while (Ptr < ProgStart) and (Ptr^ <> 0) do
            Dirs.Add(ReadString(Ptr, ProgStart));
          if (Ptr < ProgStart) and (Ptr^ = 0) then
            Inc(Ptr);

          // DWARF v2-v4 null-terminated file name table
          while (Ptr < ProgStart) and (Ptr^ <> 0) do
          begin
            var FileName := ReadString(Ptr, ProgStart);
            var DirIndex := ReadULEB128(Ptr, ProgStart); // directory index
            ReadULEB128(Ptr, ProgStart); // mod time
            ReadULEB128(Ptr, ProgStart); // file length

            if (DirIndex > 0) and (DirIndex <= UInt64(Dirs.Count)) and (Dirs[Integer(DirIndex) - 1] <> '') then
              FileName := TPath.Combine(Dirs[Integer(DirIndex) - 1], FileName);

            Files.Add(FileName);
          end;
        end;

        Ptr := ProgStart;

        // Run line number state machine
        var Address: UInt64 := 0;
        var FileIndex: Cardinal := 1;
        var LineNumber: Int64 := 1;

        while (Ptr < UnitEnd) do
        begin
          var Opcode := PByte(Ptr)^;
          Inc(Ptr);

          if (Opcode = DW_LNS_extended_op) then
          begin
            var ExtLen := ReadULEB128(Ptr, UnitEnd);
            var ExtEnd: PByte;
            if (ExtLen <= UInt64(NativeUInt(UnitEnd) - NativeUInt(Ptr))) then
              ExtEnd := Ptr + ExtLen
            else
              ExtEnd := UnitEnd;

            if (Ptr < ExtEnd) then
            begin
              var ExtOp := PByte(Ptr)^;
              Inc(Ptr);

              case ExtOp of
                DW_LNE_end_sequence:
                  begin
                    Address := 0;
                    FileIndex := 1;
                    LineNumber := 1;
                  end;
                DW_LNE_set_address:
                  begin
                    var AddrBytes := NativeUInt(ExtEnd) - NativeUInt(Ptr);
                    if (AddrBytes = 8) then
                      Address := PUInt64(Ptr)^
                    else if (AddrBytes = 4) then
                      Address := PCardinal(Ptr)^;
                  end;
                DW_LNE_define_file:
                  begin
                    var NewFileName := ReadString(Ptr, ExtEnd);
                    var NewDirIndex := ReadULEB128(Ptr, ExtEnd);
                    ReadULEB128(Ptr, ExtEnd);
                    ReadULEB128(Ptr, ExtEnd);

                    if (NewDirIndex > 0) and (NewDirIndex <= UInt64(Dirs.Count)) and (Dirs[Integer(NewDirIndex) - 1] <> '') then
                      NewFileName := TPath.Combine(Dirs[Integer(NewDirIndex) - 1], NewFileName);

                    Files.Add(NewFileName);
                  end;
                DW_LNE_set_discriminator:
                  ReadULEB128(Ptr, ExtEnd);
              end;
            end;
            Ptr := ExtEnd;
          end
          else if (Opcode < OpcodeBase) then
          begin
            case Opcode of
              DW_LNS_copy:
                EmitLine(Address, LineNumber, FileIndex, Version, Files);
              DW_LNS_advance_pc:
                Inc(Address, (ReadULEB128(Ptr, UnitEnd) div MaxOpsPerInstr) * MinInstrLength);
              DW_LNS_advance_line:
                Inc(LineNumber, ReadSLEB128(Ptr, UnitEnd));
              DW_LNS_set_file:
                FileIndex := Cardinal(ReadULEB128(Ptr, UnitEnd));
              DW_LNS_set_column:
                ReadULEB128(Ptr, UnitEnd);
              DW_LNS_negate_stmt,
              DW_LNS_set_basic_block,
              DW_LNS_set_prologue_end,
              DW_LNS_set_epilogue_begin:
                ;
              DW_LNS_const_add_pc:
                if (LineRange > 0) then
                begin
                  var Adj := 255 - OpcodeBase;
                  Inc(Address, ((UInt64(Adj) div LineRange) div MaxOpsPerInstr) * MinInstrLength);
                end;
              DW_LNS_fixed_advance_pc:
                if (Ptr + 2 <= UnitEnd) then
                begin
                  Inc(Address, PWord(Ptr)^);
                  Inc(Ptr, 2);
                end;
              DW_LNS_set_isa:
                ReadULEB128(Ptr, UnitEnd);
            else
              // Skip operands for any vendor/future standard opcode using header table
              if (Opcode >= 1) and (Integer(Opcode) - 1 < Length(StdOpcodeLengths)) then
                for var opIdx := 1 to StdOpcodeLengths[Opcode - 1] do
                  ReadULEB128(Ptr, UnitEnd);
            end;
          end
          else
          begin
            if (LineRange = 0) then
              Break;

            var Adjusted := Opcode - OpcodeBase;
            Inc(Address, ((UInt64(Adjusted) div LineRange) div MaxOpsPerInstr) * MinInstrLength);
            Inc(LineNumber, LineBase + (Adjusted mod LineRange));

            EmitLine(Address, LineNumber, FileIndex, Version, Files);
          end;
        end;

      finally
        Files.Free;
      end;
    finally
      Dirs.Free;
    end;

    Ptr := UnitEnd;
  end;
end;

procedure TDebugInfoDwarfReader.ParseDebugInfoAndAbbrev(InfoPtr: PByte; InfoSize: Cardinal; AbbrevPtr: PByte; AbbrevSize: Cardinal; StrPtr: PByte; StrSize: Cardinal; LineStrPtr: PByte; LineStrSize: Cardinal; ImageBase: UInt64; DebugInfo: TDebugInfo);
type
  TAttrDesc = record
    Attr: UInt64;
    Form: UInt64;
    ImplicitConst: Int64;
  end;
  TAbbrevEntry = record
    Code: UInt64;
    Tag: UInt64;
    HasChildren: Boolean;
    Attrs: TArray<TAttrDesc>;
  end;
var
  IPtr, IEnd, APtr, AEnd: PByte;
begin
  if (InfoPtr = nil) or (InfoSize < 11) or (AbbrevPtr = nil) or (AbbrevSize = 0) then
    Exit;

  Logger.Info('- DWARF symbols');

  IPtr := InfoPtr;
  IEnd := InfoPtr + InfoSize;
  AEnd := AbbrevPtr + AbbrevSize;

  while (IPtr + 4 <= IEnd) do
  begin
    var CuLength: UInt64;
    var IsDwarf64: Boolean;
    if not ReadUnitLength(IPtr, IEnd, CuLength, IsDwarf64) then
      Break;

    var CuEnd := IPtr + CuLength;
    var OffsetSize: Byte := 4;
    if IsDwarf64 then
      OffsetSize := 8;

    if (IPtr + 2 > CuEnd) then
      Break;
    var Version := PWord(IPtr)^;
    Inc(IPtr, 2);

    if (Version < 2) or (Version > 5) then
    begin
      IPtr := CuEnd;
      Continue;
    end;

    var AbbrevOffset: UInt64 := 0;
    var AddrSize: Byte;

    if (Version >= 5) then
    begin
      // DWARF v5 CU header: unit_type (1), address_size (1), debug_abbrev_offset (4/8)
      if (IPtr + 2 > CuEnd) then
      begin
        IPtr := CuEnd;
        Continue;
      end;
      var UnitType := IPtr^;
      Inc(IPtr);
      AddrSize := IPtr^;
      Inc(IPtr);
      if not ReadOffset(IPtr, CuEnd, IsDwarf64, AbbrevOffset) then
      begin
        IPtr := CuEnd;
        Continue;
      end;

      // Skip unit-type-specific header fields
      case UnitType of
        DW_UT_skeleton, DW_UT_split_compile:
          if (IPtr + 8 <= CuEnd) then Inc(IPtr, 8) else begin IPtr := CuEnd; Continue; end;
        DW_UT_type, DW_UT_split_type:
          if (IPtr + 8 + OffsetSize <= CuEnd) then Inc(IPtr, 8 + OffsetSize) else begin IPtr := CuEnd; Continue; end;
      end;
    end else
    begin
      // DWARF v2-v4 CU header: debug_abbrev_offset (4/8), address_size (1)
      if not ReadOffset(IPtr, CuEnd, IsDwarf64, AbbrevOffset) then
      begin
        IPtr := CuEnd;
        Continue;
      end;
      if (IPtr + 1 > CuEnd) then
      begin
        IPtr := CuEnd;
        Continue;
      end;
      AddrSize := IPtr^;
      Inc(IPtr);
    end;

    if (AbbrevOffset >= AbbrevSize) or ((AddrSize <> 4) and (AddrSize <> 8)) then
    begin
      IPtr := CuEnd;
      Continue;
    end;

    // Build abbreviation map for this compilation unit
    var AbbrevMap := TDictionary<UInt64, TAbbrevEntry>.Create;
    try
      APtr := AbbrevPtr + AbbrevOffset;

      while (APtr < AEnd) do
      begin
        var Code := ReadULEB128(APtr, AEnd);
        if (Code = 0) then
          Break;

        var Entry: TAbbrevEntry;
        Entry.Code := Code;
        Entry.Tag := ReadULEB128(APtr, AEnd);
        if (APtr >= AEnd) then
          Break;
        Entry.HasChildren := (APtr^ <> 0);
        Inc(APtr);

        var AttrList := TList<TAttrDesc>.Create;
        try
          while (APtr < AEnd) do
          begin
            var AttrName := ReadULEB128(APtr, AEnd);
            var AttrForm := ReadULEB128(APtr, AEnd);
            if (AttrName = 0) and (AttrForm = 0) then
              Break;
            var Desc: TAttrDesc;
            Desc.Attr := AttrName;
            Desc.Form := AttrForm;
            if (AttrForm = DW_FORM_implicit_const) then
              Desc.ImplicitConst := ReadSLEB128(APtr, AEnd)
            else
              Desc.ImplicitConst := 0;
            AttrList.Add(Desc);
          end;
          Entry.Attrs := AttrList.ToArray;
        finally
          AttrList.Free;
        end;

        AbbrevMap.AddOrSetValue(Code, Entry);
      end;

      var CurrentCuName := '';
      var CurrentCuModule: TDebugInfoModule := nil;
      var Aborted := False;

      while (IPtr < CuEnd) and (not Aborted) do
      begin
        var Code := ReadULEB128(IPtr, CuEnd);
        if (Code = 0) then
          Continue;

        var Abbrev: TAbbrevEntry;
        if not AbbrevMap.TryGetValue(Code, Abbrev) then
          Break;

        var Name := '';
        var LinkageName := '';
        var LowPc: UInt64 := 0;
        var HighPcVal: UInt64 := 0;
        var HasHighPc := False;
        var HighPcIsOffset := False;

        for var Attr in Abbrev.Attrs do
        begin
          var Form := Attr.Form;
          while (Form = DW_FORM_indirect) and (IPtr < CuEnd) do
            Form := ReadULEB128(IPtr, CuEnd);

          case Form of
            DW_FORM_addr:
              begin
                if (IPtr + AddrSize > CuEnd) then begin Aborted := True; Break; end;
                var AddrVal: UInt64;
                if (AddrSize = 8) then
                  AddrVal := PUInt64(IPtr)^
                else
                  AddrVal := PCardinal(IPtr)^;
                Inc(IPtr, AddrSize);

                if (Attr.Attr = DW_AT_low_pc) then
                  LowPc := AddrVal
                else if (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := AddrVal;
                  HasHighPc := True;
                  HighPcIsOffset := False;
                end;
              end;
            DW_FORM_data1, DW_FORM_ref1, DW_FORM_flag, DW_FORM_strx1, DW_FORM_addrx1:
              begin
                if (IPtr + 1 > CuEnd) then begin Aborted := True; Break; end;
                if (Form = DW_FORM_data1) and (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := IPtr^;
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
                Inc(IPtr, 1);
              end;
            DW_FORM_data2, DW_FORM_ref2, DW_FORM_strx2, DW_FORM_addrx2:
              begin
                if (IPtr + 2 > CuEnd) then begin Aborted := True; Break; end;
                if (Form = DW_FORM_data2) and (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := PWord(IPtr)^;
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
                Inc(IPtr, 2);
              end;
            DW_FORM_strx3, DW_FORM_addrx3:
              begin
                if (IPtr + 3 > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, 3);
              end;
            DW_FORM_data4, DW_FORM_ref4, DW_FORM_ref_sup4, DW_FORM_strx4, DW_FORM_addrx4:
              begin
                if (IPtr + 4 > CuEnd) then begin Aborted := True; Break; end;
                if (Form = DW_FORM_data4) and (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := PCardinal(IPtr)^;
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
                Inc(IPtr, 4);
              end;
            DW_FORM_data8, DW_FORM_ref8, DW_FORM_ref_sig8, DW_FORM_ref_sup8:
              begin
                if (IPtr + 8 > CuEnd) then begin Aborted := True; Break; end;
                if (Form = DW_FORM_data8) and (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := PUInt64(IPtr)^;
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
                Inc(IPtr, 8);
              end;
            DW_FORM_data16:
              begin
                if (IPtr + 16 > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, 16);
              end;
            DW_FORM_sec_offset, DW_FORM_strp_sup:
              begin
                if (IPtr + OffsetSize > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, OffsetSize);
              end;
            DW_FORM_ref_addr:
              begin
                // DWARF v2 uses AddrSize; DWARF v3+ uses OffsetSize (4 in DWARF32, 8 in DWARF64)
                var RefSize: Byte;
                if (Version = 2) then
                  RefSize := AddrSize
                else
                  RefSize := OffsetSize;
                if (IPtr + RefSize > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, RefSize);
              end;
            DW_FORM_string:
              begin
                var S := ReadString(IPtr, CuEnd);
                if (Attr.Attr = DW_AT_name) then
                  Name := S
                else if (Attr.Attr = DW_AT_linkage_name) or (Attr.Attr = DW_AT_MIPS_linkage_name) then
                  LinkageName := S;
              end;
            DW_FORM_strp:
              begin
                var StrOffset: UInt64;
                if not ReadOffset(IPtr, CuEnd, IsDwarf64, StrOffset) then begin Aborted := True; Break; end;
                if (StrPtr <> nil) and (StrOffset < StrSize) then
                begin
                  var S := ReadStringAt(StrPtr + StrOffset, StrPtr + StrSize);
                  if (Attr.Attr = DW_AT_name) then
                    Name := S
                  else if (Attr.Attr = DW_AT_linkage_name) or (Attr.Attr = DW_AT_MIPS_linkage_name) then
                    LinkageName := S;
                end;
              end;
            DW_FORM_line_strp:
              begin
                var StrOffset: UInt64;
                if not ReadOffset(IPtr, CuEnd, IsDwarf64, StrOffset) then begin Aborted := True; Break; end;
                if (LineStrPtr <> nil) and (StrOffset < LineStrSize) then
                begin
                  var S := ReadStringAt(LineStrPtr + StrOffset, LineStrPtr + LineStrSize);
                  if (Attr.Attr = DW_AT_name) then
                    Name := S
                  else if (Attr.Attr = DW_AT_linkage_name) or (Attr.Attr = DW_AT_MIPS_linkage_name) then
                    LinkageName := S;
                end;
              end;
            DW_FORM_block1:
              begin
                if (IPtr + 1 > CuEnd) then begin Aborted := True; Break; end;
                var Len := IPtr^;
                Inc(IPtr);
                if (IPtr + Len > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, Len);
              end;
            DW_FORM_block2:
              begin
                if (IPtr + 2 > CuEnd) then begin Aborted := True; Break; end;
                var Len := PWord(IPtr)^;
                Inc(IPtr, 2);
                if (IPtr + Len > CuEnd) then begin Aborted := True; Break; end;
                Inc(IPtr, Len);
              end;
            DW_FORM_block4:
              begin
                if (IPtr + 4 > CuEnd) then begin Aborted := True; Break; end;
                var Len := PCardinal(IPtr)^;
                Inc(IPtr, 4);
                if (Len > UInt64(NativeUInt(CuEnd) - NativeUInt(IPtr))) then begin Aborted := True; Break; end;
                Inc(IPtr, Len);
              end;
            DW_FORM_block, DW_FORM_exprloc:
              begin
                var Len := ReadULEB128(IPtr, CuEnd);
                if (Len > UInt64(NativeUInt(CuEnd) - NativeUInt(IPtr))) then begin Aborted := True; Break; end;
                Inc(IPtr, Len);
              end;
            DW_FORM_sdata:
              begin
                var Val := ReadSLEB128(IPtr, CuEnd);
                if (Attr.Attr = DW_AT_high_pc) and (Val >= 0) then
                begin
                  HighPcVal := UInt64(Val);
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
              end;
            DW_FORM_udata, DW_FORM_ref_udata, DW_FORM_strx, DW_FORM_addrx, DW_FORM_loclistx, DW_FORM_rnglistx:
              begin
                var Val := ReadULEB128(IPtr, CuEnd);
                if (Form = DW_FORM_udata) and (Attr.Attr = DW_AT_high_pc) then
                begin
                  HighPcVal := Val;
                  HasHighPc := True;
                  HighPcIsOffset := True;
                end;
              end;
            DW_FORM_implicit_const:
              if (Attr.Attr = DW_AT_high_pc) and (Attr.ImplicitConst >= 0) then
              begin
                HighPcVal := UInt64(Attr.ImplicitConst);
                HasHighPc := True;
                HighPcIsOffset := True;
              end;
            DW_FORM_flag_present:
              ;
          else
            Aborted := True;
            Break;
          end;
        end;

        if Aborted then
          Break;

        // Resolve DW_AT_high_pc after all attributes are read (handles high_pc before low_pc)
        var HighPc: UInt64 := 0;
        if HasHighPc then
        begin
          if HighPcIsOffset then
            HighPc := LowPc + HighPcVal
          else
            HighPc := HighPcVal;
        end;

        if (Abbrev.Tag = DW_TAG_compile_unit) then
        begin
          CurrentCuModule := nil;
          if (Name <> '') then
            CurrentCuName := TPath.GetFileNameWithoutExtension(Name)
          else
            CurrentCuName := '';

          if (LowPc > 0) then
          begin
            var SegmentObj: TDebugInfoSegment;
            var SegRelOffset: TDebugInfoOffset;
            if ResolveAddress(LowPc, ImageBase, DebugInfo, SegmentObj, SegRelOffset) then
            begin
              var CuSize: TDebugInfoOffset := 0;
              if (HighPc > LowPc) then
                CuSize := HighPc - LowPc;
              CurrentCuModule := FindOrCreateModule(DebugInfo, SegmentObj, SegRelOffset, CuSize, CurrentCuName, nil);
            end;
          end;
        end
        else if (Abbrev.Tag = DW_TAG_subprogram) and (LowPc > 0) then
        begin
          var SymName := Name;
          if (SymName = '') then
            SymName := LinkageName;

          if (SymName <> '') then
          begin
            var SegmentObj: TDebugInfoSegment;
            var SegRelOffset: TDebugInfoOffset;
            if ResolveAddress(LowPc, ImageBase, DebugInfo, SegmentObj, SegRelOffset) then
            begin
              var SubSize: TDebugInfoOffset := 0;
              if (HighPc > LowPc) then
                SubSize := HighPc - LowPc;

              var Module := FindOrCreateModule(DebugInfo, SegmentObj, SegRelOffset, SubSize, CurrentCuName, CurrentCuModule);
              if (Module <> nil) and (SegRelOffset >= Module.Offset) then
              begin
                if (CurrentCuModule = nil) then
                  CurrentCuModule := Module;

                SymName := DemangleMapSymbol(Module, SymName);
                if (SymName <> '') then
                begin
                  var RelOffset: TDebugInfoOffset := SegRelOffset - Module.Offset;
                  var Sym := Module.Symbols.Add(SymName, RelOffset);
                  if (Sym <> nil) and (SubSize > 0) then
                    Sym.Size := SubSize;
                end;
              end;
            end;
          end;
        end;
      end;

    finally
      AbbrevMap.Free;
    end;

    IPtr := CuEnd;
  end;

  for var Module in DebugInfo.Modules do
    Module.Symbols.CalculateSizes;
end;

procedure TDebugInfoDwarfReader.LoadFromSections(
  DebugLinePtr: PByte; DebugLineSize: Cardinal;
  DebugInfoPtr: PByte; DebugInfoSize: Cardinal;
  DebugAbbrevPtr: PByte; DebugAbbrevSize: Cardinal;
  DebugStrPtr: PByte; DebugStrSize: Cardinal;
  ImageBase: UInt64; DebugInfo: TDebugInfo;
  DebugLineStrPtr: PByte; DebugLineStrSize: Cardinal);
begin
  // Preserve architecture already set by the PE reader; default to AMD64 only if unknown
  if (DebugInfo.Architecture = IMAGE_FILE_MACHINE_UNKNOWN) then
    DebugInfo.Architecture := IMAGE_FILE_MACHINE_AMD64;

  ParseDebugInfoAndAbbrev(
    DebugInfoPtr, DebugInfoSize,
    DebugAbbrevPtr, DebugAbbrevSize,
    DebugStrPtr, DebugStrSize,
    DebugLineStrPtr, DebugLineStrSize,
    ImageBase, DebugInfo);

  ParseDebugLine(
    DebugLinePtr, DebugLineSize,
    DebugStrPtr, DebugStrSize,
    DebugLineStrPtr, DebugLineStrSize,
    ImageBase, DebugInfo);

  for var Module in DebugInfo.Modules do
    Module.CalculateSize;

  // Only compute segment size for synthetic segments (size = 0); PE segment sizes are authoritative
  for var Segment in DebugInfo.Segments do
    if (Segment.Size = 0) then
    begin
      var MaxSegmentSize: TDebugInfoOffset := 0;
      for var Module in DebugInfo.Modules do
        if (Module.Segment = Segment) then
          MaxSegmentSize := Max(MaxSegmentSize, Module.Offset + Module.Size);
      if (MaxSegmentSize > 0) then
        Segment.Size := MaxSegmentSize;
    end;
end;

procedure TDebugInfoDwarfReader.LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo);
begin
  LoadFromSections(Memory, Cardinal(Size), nil, 0, nil, 0, nil, 0, 0, DebugInfo);
end;

procedure TDebugInfoDwarfReader.LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo);
begin
  Logger.Info('Reading DWARF debug info');

  var OwnedStream: TMemoryStream := nil;
  try
    var MemoryStream: TCustomMemoryStream;

    if (not (Stream is TCustomMemoryStream)) or (Stream.Position <> 0) then
    begin
      OwnedStream := TMemoryStream.Create;
      MemoryStream := OwnedStream;

      MemoryStream.CopyFrom(Stream, Stream.Size - Stream.Position);
      MemoryStream.Position := 0;
    end
    else
      MemoryStream := TCustomMemoryStream(Stream);

    LoadDebugInfoFromMemory(PByte(MemoryStream.Memory), MemoryStream.Size, DebugInfo);
  finally
    OwnedStream.Free;
  end;
end;

end.
