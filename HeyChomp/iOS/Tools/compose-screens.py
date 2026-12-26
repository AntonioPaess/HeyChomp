"""Junta as capturas do simulador numa prancha.

Uso: python3 compose-screens.py <pasta-das-capturas> <pasta-de-saída>
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

SCREENS = [
    ("today", "Hoje"), ("chats", "Conversas"), ("chat", "Conversa"), ("team", "Equipe toda"), ("projects", "Projetos"), ("chomp", "Chomp"),
    ("rita", "Rita"), ("gantt", "Gantt"), ("elinor", "Elinor"), ("spending", "Elinor · Gastos"), ("commitments", "Elinor · Compromissos"),
    ("accounts", "Elinor · Contas"), ("ada", "Ada"), ("toni", "Toni"), ("settings", "Ajustes"), ("account", "Conta"), ("mac", "Mac"), ("icon", "Ícone do app"),
]


def main(source: Path, target: Path) -> None:
    try:
        font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 28)
    except OSError:
        font = ImageFont.load_default()
    shots = [(Image.open(source / f"{key}.png"), title) for key, title in SCREENS if (source / f"{key}.png").exists()]
    width, height = shots[0][0].size
    scale, cols, gap = 0.28, 6, 36
    tw, th = int(width * scale), int(height * scale)
    rows = (len(shots) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * tw + (cols + 1) * gap, rows * (th + 70) + gap), (40, 40, 44))
    draw = ImageDraw.Draw(sheet)
    for index, (shot, title) in enumerate(shots):
        row, col = divmod(index, cols)
        x, y = gap + col * (tw + gap), gap + row * (th + 70)
        sheet.paste(shot.resize((tw, th)), (x, y))
        draw.text((x, y + th + 14), title, fill=(230, 230, 230), font=font)
    sheet.save(target / "telas-escuro.png", optimize=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
