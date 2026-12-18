#!/usr/bin/env python3
"""Validate SynoMusic's String Catalogs.

Usage:
    python3 Scripts/check_localizations.py
    python3 Scripts/check_localizations.py --stringsdata-root build/DerivedData

The second form also checks that every key extracted by the compiler from the
app and SynoMusicCore targets exists in the corresponding String Catalog.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP_CATALOG = ROOT / "SynoMusic/Resources/Localizable.xcstrings"
INFO_CATALOG = ROOT / "SynoMusic/Resources/InfoPlist.xcstrings"
CORE_CATALOG = ROOT / "Packages/SynoMusicCore/Sources/SynoMusicCore/Resources/Localizable.xcstrings"

TARGET_LANGUAGES = ["zh-Hans", "zh-Hant", "ja", "ko", "es"]
ALL_LANGUAGES = TARGET_LANGUAGES + ["en"]

CJK = re.compile(r"[\u2e80-\u2fff\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af\uf900-\ufaff]")
CJK_PUNCTUATION = re.compile(r"[\u3000-\u303f\uff01-\uff60\uffe0-\uffef]")

# Format specifiers used by the app. This intentionally mirrors printf-style
# formatting rather than only the handful of types currently in the catalog.
SPECIFIER = re.compile(
    r"%(?:(?P<index>\d+)\$)?"
    r"(?P<flags>[-+0#']*)"
    r"(?P<width>\d*)"
    r"(?P<precision>\.\d+)?"
    r"(?P<length>hh|h|ll|l|L|z|t|j|q)?"
    r"(?P<conversion>[diuoxXfFeEgGaAcspn@])"
)

# These `one` variants intentionally remove the count because the phrase is
# more natural without it ("Add the song in album order.").
OMITTED_ARGUMENT_ALLOWED = {
    ("Add all %lld songs in album order.", "en", "one"),
    ("Add all %lld songs in album order.", "es", "one"),
}


def load_catalog(path: Path) -> dict:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def specifiers(value: str):
    """Return [(argument_index, type)] for all format specifiers in value."""
    found = []
    sequential = 0
    for match in SPECIFIER.finditer(value):
        if match.group("index"):
            index = int(match.group("index"))
        else:
            sequential += 1
            index = sequential
        type_name = (match.group("length") or "") + match.group("conversion")
        found.append((index, type_name))
    return found


def argument_types(value: str) -> dict[int, str]:
    types = {}
    for index, type_name in specifiers(value):
        previous = types.get(index)
        if previous is not None and previous != type_name:
            raise ValueError(f"argument {index} has conflicting types {previous} and {type_name} in {value!r}")
        types[index] = type_name
    return types


def contains_positional_specifier(value: str) -> bool:
    return any(match.group("index") for match in SPECIFIER.finditer(value))


def localization_values(entry: dict):
    """Yield (variant, value) for every translatable string in one localization."""
    if "stringUnit" in entry:
        yield "stringUnit", entry["stringUnit"].get("value", "")
    for variant, plural in entry.get("variations", {}).get("plural", {}).items():
        unit = plural.get("stringUnit", {})
        yield variant, unit.get("value", "")


def validate_catalog(name: str, catalog: dict, errors: list[str]) -> None:
    if catalog.get("sourceLanguage") != "en":
        errors.append(f"{name}: sourceLanguage must be 'en'")
    if catalog.get("version") not in {"1.0", "1.1", "1.2", "1.3"}:
        errors.append(f"{name}: unexpected catalog version {catalog.get('version')!r}")

    strings = catalog.get("strings", {})
    if not isinstance(strings, dict):
        errors.append(f"{name}: 'strings' must be an object")
        return

    for key, entry in sorted(strings.items()):
        if CJK.search(key) or CJK_PUNCTUATION.search(key):
            errors.append(f"{name}: source key contains CJK text: {key!r}")

        localizations = entry.get("localizations", {})
        for language in TARGET_LANGUAGES:
            if language not in localizations:
                errors.append(f"{name}: {key!r} is missing {language}")
                continue
            values = list(localization_values(localizations[language]))
            if not values:
                errors.append(f"{name}: {key!r} has an empty {language} localization")
            for variant, value in values:
                if not value:
                    errors.append(f"{name}: {key!r} has an empty {language}/{variant} value")

        # English is implicit for ordinary keys, but plural keys need explicit
        # English plural variants. Any pluralized key must provide one/other
        # for the languages that distinguish them.
        plural_languages = [
            language
            for language in ALL_LANGUAGES
            if language in localizations and "variations" in localizations[language]
        ]
        if plural_languages:
            for language in ["en", "es"]:
                variants = localizations.get(language, {}).get("variations", {}).get("plural", {})
                for required in ["one", "other"]:
                    if not variants.get(required, {}).get("stringUnit", {}).get("value"):
                        errors.append(f"{name}: {key!r} is missing {language} plural {required!r}")

        source_types = argument_types(key)
        for language in ALL_LANGUAGES:
            entry_l = localizations.get(language)
            if entry_l is None:
                continue
            for variant, value in localization_values(entry_l):
                try:
                    types = argument_types(value)
                except ValueError as error:
                    errors.append(f"{name}: {key!r} [{language}/{variant}]: {error}")
                    continue
                if len(source_types) > 1 and not contains_positional_specifier(value):
                    errors.append(f"{name}: {key!r} [{language}/{variant}] must use positional specifiers")
                for argument, type_name in source_types.items():
                    if argument not in types:
                        if (key, language, variant) not in OMITTED_ARGUMENT_ALLOWED:
                            errors.append(
                                f"{name}: {key!r} [{language}/{variant}] omits argument %{argument}"
                            )
                    elif types[argument] != type_name:
                        errors.append(
                            f"{name}: {key!r} [{language}/{variant}] argument {argument} has type "
                            f"{types[argument]!r}, expected {type_name!r}"
                        )
                for argument, type_name in types.items():
                    if argument not in source_types:
                        errors.append(
                            f"{name}: {key!r} [{language}/{variant}] references unknown argument {argument}"
                        )
                if len(source_types) == 1 and not types and (key, language, variant) not in OMITTED_ARGUMENT_ALLOWED:
                    errors.append(f"{name}: {key!r} [{language}/{variant}] has no placeholders")


def validate_info_plist(catalog: dict, errors: list[str]) -> None:
    required = {"CFBundleDisplayName", "NSLocalNetworkUsageDescription"}
    strings = catalog.get("strings", {})
    missing = required - set(strings)
    for key in sorted(missing):
        errors.append(f"InfoPlist.xcstrings: missing required key {key!r}")
    for key, entry in sorted(strings.items()):
        if entry.get("shouldTranslate") is False:
            continue
        localizations = entry.get("localizations", {})
        for language in ALL_LANGUAGES:
            unit = localizations.get(language, {}).get("stringUnit", {})
            if not unit.get("value"):
                errors.append(f"InfoPlist.xcstrings: {key!r} is missing {language}")


def collect_extracted_keys(root: Path):
    app_keys = set()
    core_keys = set()
    for path in root.rglob("*.stringsdata"):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            continue
        keys = {
            item["key"]
            for table in data.get("tables", {}).values()
            for item in table
            if "key" in item
        }
        if not keys:
            continue
        normalized = str(path)
        if "SynoMusicCore.build" in normalized:
            core_keys.update(keys)
        elif "SynoMusic.build" in normalized:
            app_keys.update(keys)
    return app_keys, core_keys


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate SynoMusic String Catalogs")
    parser.add_argument(
        "--stringsdata-root",
        type=Path,
        help="DerivedData directory containing compiler-extracted .stringsdata files",
    )
    args = parser.parse_args()

    errors: list[str] = []
    app = load_catalog(APP_CATALOG)
    info = load_catalog(INFO_CATALOG)
    core = load_catalog(CORE_CATALOG)

    validate_catalog("App Localizable.xcstrings", app, errors)
    validate_catalog("Core Localizable.xcstrings", core, errors)
    validate_info_plist(info, errors)

    if args.stringsdata_root:
        app_keys, core_keys = collect_extracted_keys(args.stringsdata_root)
        missing_app = sorted(app_keys - set(app.get("strings", {})))
        missing_core = sorted(core_keys - set(core.get("strings", {})))
        for key in missing_app:
            errors.append(f"App Localizable.xcstrings: missing extracted key {key!r}")
        for key in missing_core:
            errors.append(f"Core Localizable.xcstrings: missing extracted key {key!r}")
        print(
            f"Compiler keys checked: {len(app_keys)} app, {len(core_keys)} core "
            f"(missing: {len(missing_app)} app, {len(missing_core)} core)"
        )

    if errors:
        print(f"Localization validation failed with {len(errors)} issue(s):", file=sys.stderr)
        for error in errors[:100]:
            print(f"  - {error}", file=sys.stderr)
        if len(errors) > 100:
            print(f"  ... and {len(errors) - 100} more", file=sys.stderr)
        return 1

    print(
        "Localization validation passed: "
        f"{len(app.get('strings', {}))} app keys, {len(core.get('strings', {}))} core keys, "
        f"{len(info.get('strings', {}))} InfoPlist keys"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
