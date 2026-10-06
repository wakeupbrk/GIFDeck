#!/usr/bin/env python3
import re
import plistlib
from pathlib import Path
root = Path(__file__).resolve().parent.parent
files = [root / name for name in [
    'App/GIFDeckApp.swift', 'App/ManualHomeView.swift', 'Shared/AppEnvironment.swift',
    'Shared/PhotoImport.swift', 'Shared/ImportLibraryModel.swift', 'UI/ImportLibraryView.swift',
    'UI/AnimatedGIFView.swift', 'UI/GIFGrid.swift', 'UI/Theme.swift', 'MessagesExtension/MessagesViewController.swift']]
files += list((root / 'Core/Sources').rglob('*.swift'))
source = '\n'.join(p.read_text() for p in files)
assert not re.search(r'\b(URLSession|URLRequest|CloudKit|CKContainer|NWConnection|Firebase|WebKit|WKWebView|PHPhotoLibrary|PHAsset)\b', source)
assert not re.search(r'https?://', source)
assert 'containerURL(forSecurityApplicationGroupIdentifier:' not in source
assert 'conversation.insertAttachment(' in source and not re.search(r'conversation\.send', source)
assert 'preferredItemEncoding: .current' in source
for name in ['GIFDeck', 'GIFDeckMessages']:
    assert plistlib.loads((root / f'Config/{name}.entitlements').read_bytes()) == {}
for name in ['App-Info.plist', 'Messages-Info.plist']:
    info = plistlib.loads((root / 'Config' / name).read_bytes())
    assert not any(key.endswith('UsageDescription') for key in info)
    assert 'GIFDeckAppGroup' not in info
print(f'Privacy source audit passed: {len(files)} production Swift files; selected images only; no album sync, App Groups, network client, or automatic sending.')
