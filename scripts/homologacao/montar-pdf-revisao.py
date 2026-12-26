import json, sys
from PIL import Image
from reportlab.lib.pagesizes import A4, landscape
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
pdfmetrics.registerFont(TTFont('S', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'))
pdfmetrics.registerFont(TTFont('SB', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'))
lista, saida, data = sys.argv[1], sys.argv[2], sys.argv[3]
itens = json.load(open(lista))
W, H = A4
c = canvas.Canvas(saida, pagesize=A4)
c.setTitle('Mapa Cajueiro: telas do Financeiro para revisão visual')
# capa
c.setFont('SB', 20); c.drawString(50, H-90, 'Mapa Cajueiro')
c.setFont('SB', 15); c.drawString(50, H-118, 'Telas do módulo Financeiro para revisão visual')
c.setFont('S', 11)
linhas = [
 f'Capturas de {data}, num ambiente de testes isolado, com dados fictícios.',
 'Nada disso está no site oficial: o módulo só aparece quando for aprovado.',
 '',
 'O que olhar em cada tela:',
 '• cores, fontes, botões e cartões seguem o resto do painel?',
 '• os textos são fáceis de entender para quem não é da área financeira?',
 '• no celular, alguma coisa fica cortada, apertada ou difícil de tocar?',
 '• tabelas e etiquetas de situação (em dia, tolerância, suspenso) ficam claras?',
 '',
 'São 6 telas no computador e as mesmas 6 no celular. Telas longas ocupam mais de uma página.',
 '',
 'O que o Claude já notou (para você confirmar ou descartar):',
 '• no celular, a tabela de Cobranças é mais larga que a tela: a coluna do Asaas',
 '  e o botão "Registrar pagamento" só aparecem rolando para o lado;',
 '• no celular, o título "Painel do Mapa" quebra em três linhas no topo;',
 '• o subtítulo diz "pagamentos confirmados manualmente" mesmo com o Asaas ligado.',
]
y = H-160
for l in linhas: c.drawString(50, y, l); y -= 17
y -= 10
for i, it in enumerate(itens):
    c.drawString(60, y, f"• {it['titulo']} ({it['quem']})"); y -= 15
c.showPage()
pag = 1
paginas_de = []
for it in itens:
    img = Image.open(it['arquivo']).convert('RGB'); iw, ih = img.size
    maxw, maxh = W-80, H-110
    esc = min(maxw/iw, 1.0 if iw <= 500 else maxw/iw)
    if it['quem'] == 'celular': esc = min(maxw/iw, maxh/844)
    fatia = int(maxh/esc)
    partes = max(1, -(-ih // fatia))
    for k in range(partes):
        pedaco = img.crop((0, k*fatia, iw, min(ih, (k+1)*fatia)))
        arq = f"/tmp/fatia-{pag}.png"; pedaco.save(arq)
        pw, ph = pedaco.size; dw, dh = pw*esc, ph*esc
        pag += 1
        c.setFont('SB', 13); c.drawString(40, H-45, f"{it['titulo']} ({it['quem']})" + (f" · parte {k+1} de {partes}" if partes > 1 else ''))
        c.setFont('S', 9.5); c.drawString(40, H-62, it['explicacao'][:115])
        c.setFont('S', 8); c.drawRightString(W-40, 25, f'página {pag}')
        c.drawImage(arq, (W-dw)/2, H-75-dh, dw, dh)
        c.showPage()
c.save()
print('ok', saida, pag, 'páginas')
