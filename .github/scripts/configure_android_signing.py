#!/usr/bin/env python3
"""Patches Flutter's generated Android app Gradle file to use android/key.properties for release signing."""

from pathlib import Path
import re
import sys

def patch_kts(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    if "keyProperties" in text:
        print("KTS signing already configured")
        return

    imports = (
        "import java.io.FileInputStream\n"
        "import java.util.Properties\n\n"
    )
    props_loader = (
        "val keyPropertiesFile = rootProject.file(\"key.properties\")\n"
        "val keyProperties = Properties()\n"
        "if (keyPropertiesFile.exists()) {\n"
        "    keyProperties.load(FileInputStream(keyPropertiesFile))\n"
        "}\n\n"
    )
    text = imports + props_loader + text

    signing_block = """
    signingConfigs {
        create("release") {
            if (keyPropertiesFile.exists()) {
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
            }
        }
    }
"""
    # Insert signingConfigs before buildTypes {
    text = re.sub(r"(\n\s*buildTypes\s*\{)", signing_block + r"\1", text, count=1)
    # Replace debug signingConfig inside release buildType
    text = re.sub(
        r"(signingConfig\s*=\s*signingConfigs\.getByName\(\"debug\"\))",
        'signingConfig = if (keyPropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
        text,
    )
    path.write_text(text, encoding="utf-8")
    print(f"Patched Kotlin DSL signing in {path}")


def patch_groovy(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    if "keystoreProperties" in text:
        print("Groovy signing already configured")
        return

    loader = (
        "def keystoreProperties = new Properties()\n"
        "def keystorePropertiesFile = rootProject.file('key.properties')\n"
        "if (keystorePropertiesFile.exists()) {\n"
        "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
        "}\n\n"
    )
    text = loader + text

    signing_block = """
    signingConfigs {
        release {
            if (keystorePropertiesFile.exists()) {
                keyAlias keystoreProperties['keyAlias']
                keyPassword keystoreProperties['keyPassword']
                storeFile file(keystoreProperties['storeFile'])
                storePassword keystoreProperties['storePassword']
            }
        }
    }
"""
    text = re.sub(r"(\n\s*buildTypes\s*\{)", signing_block + r"\1", text, count=1)
    text = re.sub(
        r"signingConfig\s+signingConfigs\.debug",
        "signingConfig keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug",
        text,
    )
    path.write_text(text, encoding="utf-8")
    print(f"Patched Groovy signing in {path}")


def main() -> None:
    kts = Path("android/app/build.gradle.kts")
    groovy = Path("android/app/build.gradle")
    if kts.exists():
        patch_kts(kts)
    elif groovy.exists():
        patch_groovy(groovy)
    else:
        print("ERROR: Neither build.gradle.kts nor build.gradle found", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
