from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
source = (root / 'Shared/PowerDiagnostics.swift').read_text()
rules = source[source.index('enum RefreshRules'):source.index('struct FeatureSettings')]
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory)
    (path/'main.swift').write_text('import Foundation\n' + rules + (root/'Tests/check-refresh.swift').read_text())
    subprocess.run(['xcrun','swiftc','-module-cache-path',str(path/'cache'),str(path/'main.swift'),'-o',str(path/'checks')],check=True)
    subprocess.run([str(path/'checks')],check=True)
