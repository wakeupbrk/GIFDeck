#!/usr/bin/env python3
import plistlib
import sys
from pathlib import Path

team, output = sys.argv[1:]
options = {"method": "debugging", "teamID": team, "signingStyle": "automatic",
           "stripSwiftSymbols": True, "manageAppVersionAndBuildNumber": False}
Path(output).write_bytes(plistlib.dumps(options))
