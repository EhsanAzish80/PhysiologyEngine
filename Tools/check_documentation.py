"""Check new guide links, figure metadata and participant-publication boundaries."""
import argparse
import re
from pathlib import Path
from urllib.parse import unquote
from xml.etree import ElementTree

root = Path(__file__).resolve().parents[1]
guide = root / 'Documentation'
markdown = [*sorted(root.glob('*.md')), *sorted(guide.glob('*.md'))]
for path in markdown:
    for target in re.findall(r'\]\(([^)]+)\)', path.read_text()):
        if target.startswith(('https://', 'http://', '#', 'mailto:')):
            continue
        destination = (path.parent / unquote(target.split('#', 1)[0])).resolve()
        assert destination.is_relative_to(root), f'Out-of-repo link: {path.name}: {target}'
        assert destination.exists(), f'Broken link: {path.name}: {target}'

# Pass local identifiers at review time; never commit a private-identity list.
parser = argparse.ArgumentParser()
parser.add_argument('--deny-name', action='append', default=[])
private_names = parser.parse_args().deny_name
for path in guide.rglob('*'):
    if not path.is_file():
        continue
    text = path.read_text()
    for name in private_names:
        assert not re.search(r'\b' + re.escape(name) + r'\b', text, re.I), f'Participant name: {path.name}'
    for forbidden in ['/Users/', '/Volumes/', 'output/private-exports']:
        assert forbidden not in text, f'Private path/contact in {path.name}'
    if path.suffix == '.svg':
        tree = ElementTree.fromstring(text)
        assert tree.find('{http://www.w3.org/2000/svg}title') is not None
        assert 'PhysiologyEngine documentation' in text
        assert '<script' not in text and '<image' not in text
        assert 'Historical public' in text or 'Synthetic' in text
assert len(list(guide.glob('figures/*.svg'))) == 5
print(f'Checked {len(markdown)} Markdown files and 5 self-contained, attributed SVG figures')
