"""Create a handoff ZIP with this source package and the user's Vivado outputs."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

MODES = ("hw_test", "expansion_test", "storage_test", "shell")


def build_files(build_dir, mode):
    directory = build_dir / mode
    xci_paths = sorted((directory / "project").rglob("lab12_mig.xci"))
    if not xci_paths:
        raise ValueError(f"Missing lab12_mig.xci under {directory / 'project'}")
    first = xci_paths[0]
    if any(path.read_bytes() != first.read_bytes() for path in xci_paths[1:]):
        raise ValueError(f"Multiple different lab12_mig.xci files under {directory / 'project'}")
    files = [first, directory / "timing.rpt", directory / f"lab12_{mode}.bit"]
    drc = directory / "drc.rpt"
    if drc.is_file():
        files.append(drc)
    for path in files:
        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing or empty build output: {path}")
    return files


def main():
    root = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path, help="Vivado project root containing build/")
    parser.add_argument("--modes", nargs="+", choices=MODES, default=MODES)
    parser.add_argument("--output", type=Path, default=root.parent / "lab12_hardware_complete.zip")
    args = parser.parse_args()
    output = args.output.resolve()
    if output.exists():
        parser.error(f"Output already exists: {output}. Choose another --output path.")

    source_dirs = [root / "lab12_hw_contrib", root / "verification"]
    if not all(directory.is_dir() for directory in source_dirs):
        parser.error("Extract the whole source ZIP before running this script.")

    archive_files = [(root / name, name) for name in ("README.md", "add_vivado_outputs.py")]
    for directory in source_dirs:
        archive_files.extend(
            (path, path.relative_to(root)) for path in sorted(directory.rglob("*")) if path.is_file()
        )
    try:
        for mode in dict.fromkeys(args.modes):
            files = build_files(args.project.resolve() / "build", mode)
            archive_files.extend((path, Path("vivado") / mode / path.name) for path in files)
        with TemporaryDirectory(dir=output.parent) as work:
            temporary = Path(work) / output.name
            with ZipFile(temporary, "w", compression=ZIP_DEFLATED) as archive:
                for path, name in archive_files:
                    archive.write(path, name)
            temporary.replace(output)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(output)


if __name__ == "__main__":
    main()
