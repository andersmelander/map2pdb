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
// Debug info reader for PE files (.exe / .dll) containing embedded TD32 debug
// info.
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
  WinApi.Windows;

const
  IMAGE_DEBUG_TYPE_UNKNOWN = 0;
  IMAGE_DEBUG_TYPE_BORLAND = 9;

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
  if SameText(SecName, '.debug') then
    Result := sctDEBUG
  else
  if ((Characteristics and (IMAGE_SCN_CNT_CODE or IMAGE_SCN_MEM_EXECUTE)) <> 0) then
    Result := sctCODE
  else
    Result := sctDATA;
end;

function PeSectionName(const Sec: TImageSectionHeader): string;
var
  Buf: array[0..IMAGE_SIZEOF_SHORT_NAME] of AnsiChar;
begin
  Move(Sec.Name[0], Buf[0], IMAGE_SIZEOF_SHORT_NAME);
  Buf[IMAGE_SIZEOF_SHORT_NAME] := #0;
  Result := string(PAnsiChar(@Buf[0]));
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
            if (Opt64.NumberOfRvaAndSizes > IMAGE_DIRECTORY_ENTRY_DEBUG) then
            begin
              DebugDirRva := Opt64.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].VirtualAddress;
              DebugDirSize := Opt64.DataDirectory[IMAGE_DIRECTORY_ENTRY_DEBUG].Size;
            end;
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
              var SecName := PeSectionName(SecPtr^);
              if (SecName = '') or (DebugInfo.Segments.FindByName(SecName) <> nil) then
                SecName := Format('SEG%d', [i + 1]);

              var SecClass := PeSectionClassType(SecName, SecPtr.Characteristics);
              var SegmentObj := DebugInfo.Segments.Add(Cardinal(i + 1), SecName, SecClass);
              SegmentObj.Characteristics := SecPtr.Characteristics;
              SegmentObj.Offset := SecPtr.VirtualAddress;
              SegmentObj.Size := SecPtr.Misc.VirtualSize;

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

    if (TD32Ptr <> nil) and (TD32Size > 0) then
      LoadDebugInfoFromMemory(TD32Ptr, Int64(TD32Size), DebugInfo)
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
