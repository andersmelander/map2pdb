# map2pdb Delphi IDE Wizard

The **`map2pdb_wizard`** design-time package integrates `map2pdb` directly into the Delphi IDE. It replaces the manual **Tools → Configure Tools...** setup with a dedicated **Tools → map2pdb** submenu, an IDE Options configuration page, pre-flight project verification, and integrated IDE Messages pane output.

## Features

- **In-process execution**: Links the `map2pdb` engine directly into the wizard package — no external `map2pdb.exe` path configuration is required.
- **Named option sets**: Configure multiple reusable presets (e.g., full PDB, code-segment-only PDB, YAML export) directly in the IDE Options dialog.
- **Tools menu integration**: Adds a **Tools → map2pdb** submenu listing all configured option sets plus a **Configure...** shortcut.
  ![Tools sub-menu](map2pdb_wizard_tools_menu.png)
- **Pre-flight project verification**: <br/>
  ![Preflight check](map2pdb_wizard_preflight.png)
  - Checks that the active project's active build configuration/platform has the required compiler and linker options enabled for the chosen input format.
  - Offers to enable missing options and rebuild/compile automatically.
  - Detects unsaved editor buffers and source files modified since the last compile/link, offering to save and recompile before running `map2pdb`.
- **IDE Messages pane output**: Runs `map2pdb` asynchronously on a background thread and streams log messages to a dedicated **`map2pdb`** tab in the IDE Messages view. <br/>
  ![Message output](map2pdb_wizard_messages.png)

## Requirements

- Supports Delphi 11 and later, both 32-bit and 64-bit IDEs.

## Building & Installing

The wizard package is located at `Source\map2pdb_wizard.dproj` (also included in `map2pdb_group.groupproj`).

1. Open `Source\map2pdb_wizard.dproj` in Delphi (Delphi 11 Alexandria or later).
2. Select the target platform matching your IDE:
   - **Windows 32-bit** (`Win32`) for the 32-bit IDE.
   - **Windows 64-bit** (`Win64`) for the 64-bit IDE (Delphi 12.3+).
3. Right-click **`map2pdb_wizard`** in the Project Manager and select **Install**.

The package uses `{$LIBSUFFIX AUTO}`, so the compiled BPL automatically receives the version suffix for your Delphi release (e.g., `map2pdb_wizard370.bpl` for Delphi 13) and is output to `Bin\$(Platform)\$(Config)`.

## Configuration

Open **Tools → Options → Third Party → map2pdb** (or select **Tools → map2pdb → Configure...**).

![Options page](map2pdb_wizard_options.png)

### Option Sets

![Option Sets](map2pdb_options-option-sets.png)

The top section lists all configured option sets with their **Name** and a live **Summary** of their settings. Use **Add**, **Duplicate**, and **Delete** to manage option sets.

On first run, two default option sets are created automatically:

1. **Default (MAP -> PDB)** — Reads `.map`, writes `.pdb`, binds the PE binary, block size `4096`, no filters.
2. **Code Only (MAP -> PDB, Segment 0001)** — Same as above, with an **Include** filter for `Code segment` (`0001`).

### Option Set Settings

![Option Set settings](map2pdb_options-option-set-settings.png)

Selecting an option set lets you edit its settings live:

| Setting | Description | Default |
| --- | --- | --- |
| **Name** | Display name shown in the **Tools → map2pdb** submenu. | *(required)* |
| **Output** | Output format: **PDB** or **YAML**. | `PDB` |
| **Bind to PE binary** | Patches the active project's target `.exe`/`.dll`/`.bpl` to reference the generated `.pdb`. Disabled for **YAML** output. | Checked |
| **Input format** | Debug info source: `MAP`, `TDS`, `TD32 (PE)`, or `JDBG`. | `MAP` |
| **Block size** | MSF block size: `1024`, `2048`, `4096`, `8192`, `16384`, or `32768`. | `4096` |
| **Verbose output** | Emits detailed informational messages (`lcInfo`) to the IDE Messages pane. | Unchecked |
| **Debug & validation** | Emits debug diagnostics (`lcDebug`) and runs post-import validation. | Unchecked |

### Filters

![Option Set filters](map2pdb_options-option-set-filters.png)

Each option set can define any number of **Include** and **Exclude** filters. Filters are displayed in a 3-column list (**Action**, **Name**, **Value**) sorted with **Include** filters before **Exclude** filters.

- **Include ![Include](map2pdb_wizard_include.png)**: Adds an Include filter using the **Name** and **Value** fields below the list.
- **Exclude ![Exclude](map2pdb_wizard_exclude.png)**: Adds an Exclude filter using the **Name** and **Value** fields below the list.
- **Delete ![Delete](map2pdb_wizard_delete.png)**: Removes the selected filter.

Selecting a preset from the editable **Name** combo box automatically populates the **Value** field:

| Preset Name | Value |
| --- | --- |
| Code segment | `0001` |
| DevExpress | `dx*;cx*` |
| Data Access | `data.*;firedac.*;datasnap.*` |
| VCL | `vcl.*` |
| WinAPI | `winapi.*` |
| Web and network | `soap.*;web.*;id*` |
| TeeChart | `vcltee.*` |

You can also type any custom name and semicolon-separated wildcard mask or 4-digit segment index directly.

## Usage

1. Make sure the desired project is active in the Project Manager.
2. Select **Tools → map2pdb → \<Option Set Name\>**.
3. The wizard performs pre-flight checks on the active project and build configuration:
   - **MAP**: Requires full **Debug information** (`DCC_DebugInformation = 2`) and **Detailed MAP file** (`DCC_MapFile = 3`).
   - **TD32 (PE)**: Requires full **Debug information** and **Include TD32 debug info** (`DCC_DebugInfoInExe = True`).
   - **TDS**: Requires full **Debug information** and **Place debug information in separate TDS file** (`DCC_DebugInfoInTds = True`).
   - **JDBG**: Checks that the `.jdbg` file exists (JDBG files are generated externally, e.g., via `MakeJclDbg`).
4. If required options are missing, the wizard prompts to **Enable options and Rebuild** (full Build if Debug Information was newly enabled, or Make/Link if only a linker option changed), **Continue anyway** (if the input file already exists), or **Cancel**.
5. If unsaved editor buffers or modified source files newer than the compiled output are detected, the wizard prompts to **Save, Compile & Run map2pdb**, **Run anyway**, or **Cancel**.
6. `map2pdb` runs in the background and streams progress, warnings, errors, and elapsed time to the **`map2pdb`** tab in the IDE Messages pane.

## Settings Storage

Configuration is stored as JSON in the Windows Registry under:

```text
HKEY_CURRENT_USER\Software\Melander\map2pdb
  Value: OptionSets (REG_SZ)
```
