unit debug.info.reader.pe;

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
  System.Classes,
  debug.info,
  debug.info.reader.td32;

// -----------------------------------------------------------------------------
//
//      TDebugInfoPeReader
//
// -----------------------------------------------------------------------------
// Debug info reader for PE files (.exe / .dll) containing embedded TD32 or
// DWARF debug info.
// -----------------------------------------------------------------------------
type
  TDebugInfoPeReader = class(TDebugInfoTd32Reader)
  public
    procedure LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo); override;
  end;


// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------

implementation

uses
  System.Math,
  System.SysUtils,
  WinApi.Windows,
  debug.info.reader.dwarf;

const
  IMAGE_DEBUG_TYPE_UNKNOWN = 0;
  IMAGE_DEBUG_TYPE_BORLAND = 9;
  COFF_SYMBOL_SIZE = 18; // SizeOf(IMAGE_SYMBOL)

function PeSectionClassType(const SecName: string; Characteristics: DWORD): TDebugInfoSegmentClass;
begin
  if SameText(SecName, '.itext') then
    Result := sctICODE
  else
  if SameText(SecName, '.tls') then
    Result := sctTLS
  else
  if SameText(SecName, '.rsrc') then
    Result := sctRSRC
  else
  if SameText(SecName, '.idata') or SameText(SecName, '.didata') then
    Result := sctIDATA
  else
  if SameText(SecName, '.edata') then
    Result := sctEDATA
  else
  if SameText(SecName, '.debug') or SecName.StartsWith('.debug_', True) then
    Result := sctDEBUG
  else
  if ((Characteristics and (IMAGE_SCN_CNT_CODE or IMAGE_SCN_MEM_EXECUTE)) <> 0) then
    Result := sctCODE
  else
    Result := sctDATA;
end;

function PeSectionName(const Sec: TImageSectionHeader; BasePtr: PByte; MemorySize, StrTabOffset: NativeUInt): string;
var
  Buf: array[0..IMAGE_SIZEOF_SHORT_NAME] of AnsiChar;
begin
  Move(Sec.Name[0], Buf[0], IMAGE_SIZEOF_SHORT_NAME);
  Buf[IMAGE_SIZEOF_SHORT_NAME] := #0;
  Result := string(PAnsiChar(@Buf[0]));

  // PE/COFF long section names (> 8 bytes) are stored as "/<decimal_offset>"
  // referencing the COFF string table immediately following the symbol table.
  if (StrTabOffset > 0) and (Length(Result) > 1) and (Result[1] = '/') then
  begin
    var NameOff: Integer;
    if TryStrToInt(Copy(Result, 2, MaxInt), NameOff) and (NameOff >= 4) and
       (StrTabOffset + NativeUInt(NameOff) < MemorySize) then
    begin
      var P := BasePtr + StrTabOffset + NativeUInt(NameOff);
      var EndPtr := BasePtr + MemorySize;
      var Len: NativeInt := 0;
      while (P + Len < EndPtr) and (PByte(P + Len)^ <> 0) do
        Inc(Len);
      if (Len > 0) then
      begin
        var Raw: UTF8String;
        SetString(Raw, PAnsiChar(P), Len);
        Result := UTF8ToString(Raw);
      end;
    end;
  end;
end;

// -----------------------------------------------------------------------------
//
//      TDebugInfoPeReader
//
// -----------------------------------------------------------------------------
procedure TDebugInfoPeReader.LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo);
begin
  Logger.Info('Reading PE executable debug info');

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

    var BasePtr := PByte(MemoryStream.Memory);
    var MemorySize: NativeUInt := NativeUInt(MemoryStream.Size);

    var TD32Ptr: PByte := nil;
    var TD32Size: NativeUInt := 0;

    var ImageBase: UInt64 := 0;
    var DwarfLinePtr: PByte := nil;
    var DwarfLineSize: Cardinal := 0;
    var DwarfInfoPtr: PByte := nil;
    var DwarfInfoSize: Cardinal := 0;
    var DwarfAbbrevPtr: PByte := nil;
    var DwarfAbbrevSize: Cardinal := 0;
    var DwarfStrPtr: PByte := nil;
    var DwarfStrSize: Cardinal := 0;
    var DwarfLineStrPtr: PByte := nil;
    var DwarfLineStrSize: Cardinal := 0;

    // Inspect PE DOS Header
    if (MemorySize >= SizeOf(TImageDosHeader)) then
    begin
      var DosHeader := PImageDosHeader(BasePtr);
      if (DosHeader.e_magic = IMAGE_DOS_SIGNATURE) and (DosHeader._lfanew > 0) and
         (NativeUInt(DosHeader._lfanew) + SizeOf(DWORD) + SizeOf(TImageFileHeader) <= MemorySize) then
      begin
        var NtHeaderPtr := BasePtr + DosHeader._lfanew;
        var NtSignature := PDWORD(NtHeaderPtr)^;

        if (NtSignature = IMAGE_NT_SIGNATURE) then
        begin
          var FileHeaderPtr := NtHeaderPtr + SizeOf(DWORD);
          var FileHeader := PImageFileHeader(FileHeaderPtr);

          DebugInfo.Architecture := FileHeader.Machine;

          var OptHeaderPtr := FileHeaderPtr + SizeOf(TImageFileHeader);
          var OptMagic := PWord(OptHeaderPtr)^;

          var DebugDirRva: Cardinal := 0;
          var DebugDirSize: Cardinal := 0;

          if (OptMagic = IMAGE_NT_OPTIONAL_HDR32_MAGIC) and
             (NativeUInt(DosHeader._lfanew) + SizeOf(DWORD) + SizeOf(TImageFileHeader) + SizeOf(TImageOptionalHeader32) <= MemorySize) then
          begin
            var Opt32 := PImageOptionalHeader32(OptHeaderPtr);
            ImageBase := Opt32.ImageBase;
            if (Opt32.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_DEBUG) then
            begin
              DebugDirRva := Opt32.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].VirtualAddress;
              DebugDirSize := Opt32.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].Size;
            end;
          end;

          if (OptMagic = IMAGE_NT_OPTIONAL_HDR64_MAGIC) and
             (NativeUInt(DosHeader._lfanew) + SizeOf(DWORD) + SizeOf(TImageFileHeader) + SizeOf(TImageOptionalHeader64) <= MemorySize) then
          begin
            var Opt64 := PImageOptionalHeader64(OptHeaderPtr);
            ImageBase := Opt64.ImageBase;
            if (Opt64.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_DEBUG) then
            begin
              DebugDirRva := Opt64.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].VirtualAddress;
              DebugDirSize := Opt64.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].Size;
            end;
          end;

          // Compute COFF string table offset for resolving long section names ("/<offset>")
          var StrTabOffset: NativeUInt := 0;
          if (FileHeader.PointerToSymbolTable > 0) then
          begin
            var CandidateStrTab := NativeUInt(FileHeader.PointerToSymbolTable) + NativeUInt(FileHeader.NumberOfSymbols) * COFF_SYMBOL_SIZE;
            if (CandidateStrTab + SizeOf(DWORD) <= MemorySize) then
              StrTabOffset := CandidateStrTab;
          end;

          // Locate section headers to populate segments and map RVA -> PointerToRawData
          var SectionHeaderOffset: NativeUInt := NativeUInt(DosHeader._lfanew) + SizeOf(DWORD) + SizeOf(TImageFileHeader) + FileHeader.SizeOfOptionalHeader;
          var NumSections := FileHeader.NumberOfSections;

          if (SectionHeaderOffset + NativeUInt(NumSections) * SizeOf(TImageSectionHeader) <= MemorySize) then
          begin
            var DebugDirFileOffset: NativeUInt := 0;
            for var i := 0 to NumSections - 1 do
            begin
              var SecPtr := PImageSectionHeader(BasePtr + SectionHeaderOffset + NativeUInt(i) * SizeOf(TImageSectionHeader));
              var SecSpan := Max(SecPtr.Misc.VirtualSize, SecPtr.SizeOfRawData);

              // Populate segment from PE section header (1-based index matches TD32 segment indices)
              var SecName := PeSectionName(SecPtr^, BasePtr, MemorySize, StrTabOffset);
              var OrigSecName := SecName;
              if (SecName = '') or (DebugInfo.Segments.FindByName(SecName) <> nil) then
                SecName := Format('SEG%d', [i + 1]);

              var SecClass := PeSectionClassType(SecName, SecPtr.Characteristics);
              var SegmentObj := DebugInfo.Segments.Add(Cardinal(i + 1), SecName, SecClass);
              SegmentObj.Characteristics := SecPtr.Characteristics;
              SegmentObj.Offset := SecPtr.VirtualAddress;
              SegmentObj.Size := SecPtr.Misc.VirtualSize;

              // Capture embedded DWARF sections if present in the file
              if (SecPtr.PointerToRawData > 0) and (SecPtr.SizeOfRawData > 0) and
                 (NativeUInt(SecPtr.PointerToRawData) + SecPtr.SizeOfRawData <= MemorySize) then
              begin
                var DataSize: Cardinal := SecPtr.SizeOfRawData;
                if (SecPtr.Misc.VirtualSize > 0) and (SecPtr.Misc.VirtualSize < DataSize) then
                  DataSize := SecPtr.Misc.VirtualSize;

                if SameText(OrigSecName, '.debug_line') then
                begin
                  DwarfLinePtr := BasePtr + SecPtr.PointerToRawData;
                  DwarfLineSize := DataSize;
                end
                else if SameText(OrigSecName, '.debug_info') then
                begin
                  DwarfInfoPtr := BasePtr + SecPtr.PointerToRawData;
                  DwarfInfoSize := DataSize;
                end
                else if SameText(OrigSecName, '.debug_abbrev') then
                begin
                  DwarfAbbrevPtr := BasePtr + SecPtr.PointerToRawData;
                  DwarfAbbrevSize := DataSize;
                end
                else if SameText(OrigSecName, '.debug_str') then
                begin
                  DwarfStrPtr := BasePtr + SecPtr.PointerToRawData;
                  DwarfStrSize := DataSize;
                end
                else if SameText(OrigSecName, '.debug_line_str') then
                begin
                  DwarfLineStrPtr := BasePtr + SecPtr.PointerToRawData;
                  DwarfLineStrSize := DataSize;
                end;
              end;

              if (DebugDirRva <> 0) and (DebugDirFileOffset = 0) and
                 (DebugDirRva >= SecPtr.VirtualAddress) and (DebugDirRva < SecPtr.VirtualAddress + SecSpan) then
              begin
                DebugDirFileOffset := NativeUInt(DebugDirRva - SecPtr.VirtualAddress) + SecPtr.PointerToRawData;
              end;
            end;

            if (DebugDirRva <> 0) and (DebugDirSize > 0) and
               (DebugDirFileOffset > 0) and (DebugDirFileOffset + SizeOf(TImageDebugDirectory) <= MemorySize) then
            begin
              // Delphi linkers set DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].Size to the
              // number of debug directory entries (e.g. 1) rather than the byte size (28).
              var NumDebugEntries: Cardinal;
              if (DebugDirSize < SizeOf(TImageDebugDirectory)) then
                NumDebugEntries := DebugDirSize
              else
                NumDebugEntries := DebugDirSize div SizeOf(TImageDebugDirectory);

              for var d := 0 to NumDebugEntries - 1 do
              begin
                var DirEntryOffset := DebugDirFileOffset + NativeUInt(d) * SizeOf(TImageDebugDirectory);
                if (DirEntryOffset + SizeOf(TImageDebugDirectory) > MemorySize) then
                  Break;

                var DebugDir := PImageDebugDirectory(BasePtr + DirEntryOffset);
                // Delphi linkers emit IMAGE_DEBUG_TYPE_UNKNOWN (0) for embedded TD32;
                // other Borland linkers emit IMAGE_DEBUG_TYPE_BORLAND (9).
                if ((DebugDir._Type = IMAGE_DEBUG_TYPE_BORLAND) or (DebugDir._Type = IMAGE_DEBUG_TYPE_UNKNOWN)) and
                   (DebugDir.PointerToRawData > 0) and
                   (DebugDir.SizeOfData >= SizeOf(TTD32Header)) and
                   (NativeUInt(DebugDir.PointerToRawData) + DebugDir.SizeOfData <= MemorySize) then
                begin
                  var CandidatePtr := BasePtr + DebugDir.PointerToRawData;
                  if IsValidTD32Signature(PTD32Header(CandidatePtr).Signature) then
                  begin
                    TD32Ptr := CandidatePtr;
                    TD32Size := DebugDir.SizeOfData;
                    Logger.Info('- Found Borland TD32 debug entry in PE debug directory (Offset: $%.8X, Size: $%.8X)',
                      [DebugDir.PointerToRawData, DebugDir.SizeOfData]);
                    Break;
                  end;
                end;
              end;
            end;
          end;
        end;
      end;
    end;

    var HasEofTD32 := (MemorySize >= SizeOf(TTD32Header)) and
      IsValidTD32Signature(PTD32Header(BasePtr + MemorySize - SizeOf(TTD32Header)).Signature);
    var HasDwarf := ((DwarfInfoPtr <> nil) and (DwarfAbbrevPtr <> nil)) or (DwarfLinePtr <> nil);

    if (TD32Ptr <> nil) and (TD32Size > 0) then
      LoadDebugInfoFromMemory(TD32Ptr, Int64(TD32Size), DebugInfo)
    else if HasEofTD32 then
    begin
      Logger.Info('- Borland debug directory entry not found, using EOF TD32 trailer');
      LoadDebugInfoFromMemory(BasePtr, Int64(MemorySize), DebugInfo);
    end
    else if HasDwarf then
    begin
      Logger.Info('- Found embedded DWARF sections in PE executable');
      var DwarfReader := TDebugInfoDwarfReader.Create;
      try
        DwarfReader.LoadFromSections(
          DwarfLinePtr, DwarfLineSize,
          DwarfInfoPtr, DwarfInfoSize,
          DwarfAbbrevPtr, DwarfAbbrevSize,
          DwarfStrPtr, DwarfStrSize,
          ImageBase, DebugInfo,
          DwarfLineStrPtr, DwarfLineStrSize);
      finally
        DwarfReader.Free;
      end;
    end
    else
    begin
      Logger.Info('- Borland debug directory entry not found, checking EOF TD32 trailer');
      LoadDebugInfoFromMemory(BasePtr, Int64(MemorySize), DebugInfo);
    end;

  finally
    OwnedStream.Free;
  end;
end;

end.
