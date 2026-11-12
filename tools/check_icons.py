# Confere se todo ícone usado em apps/flutter_app/lib está na fonte de ícones do app compilado.
# Motivo (12/11/2026): ao alternar a compilação entre as ferramentas de diagnóstico (tool/*.dart) e o
# app na mesma pasta, o Flutter manteve uma fonte de ícones antiga e a engrenagem apareceu em branco.
# Uso: python tools/check_icons.py   (precisa do pacote fonttools)
import pathlib
import re
import sys

from fontTools.ttLib import TTFont

root = pathlib.Path(__file__).resolve().parent.parent
app = root / 'apps' / 'flutter_app'
font = app / 'build' / 'windows' / 'x64' / 'runner' / 'Release' / 'data' / 'flutter_assets' / 'fonts' / 'MaterialIcons-Regular.otf'
icons_dart = pathlib.Path('C:/dev/flutter/packages/flutter/lib/src/material/icons.dart')

codepoints = {}
for m in re.finditer(r'static const IconData (\w+) = IconData\(\s*(0x[0-9a-fA-F]+)', icons_dart.read_text(encoding='utf-8')):
    codepoints[m.group(1)] = int(m.group(2), 16)

used = set()
for f in (app / 'lib').rglob('*.dart'):
    used.update(re.findall(r'Icons\.(\w+)', f.read_text(encoding='utf-8')))

cmap = TTFont(str(font)).getBestCmap()
missing = sorted(n for n in used if n in codepoints and codepoints[n] not in cmap)
unknown = sorted(n for n in used if n not in codepoints)
# Mensagens sem acento: o console do Windows nem sempre mostra UTF-8.
print(f'{len(used)} icones usados; {len(cmap)} na fonte do app compilado.')
if unknown:
    print('Aviso: nao encontrados em icons.dart:', ', '.join(unknown))
if missing:
    print('FALTANDO na fonte (vao aparecer em branco):', ', '.join(missing))
    sys.exit(1)
print('ICONES OK')
