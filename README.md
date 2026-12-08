# PeakShot

Тактический 5v5 шутер в духе Counter-Strike на Godot 4.7: закупка и экономика, бомба на точках A/B, распрыжка, отдача с заучиваемым разбросом, гранаты и боты.

## Запуск

1. Установите [Godot 4.7](https://godotengine.org/download).
2. Склонируйте репозиторий и в Godot нажмите **Import** → выберите `project.godot`.
3. Нажмите **F5**.

## Управление

| Клавиша | Действие |
|---|---|
| WASD | движение |
| Shift | тихий шаг |
| Ctrl / C | присесть |
| Пробел | прыжок (распрыжка) |
| ЛКМ | выстрел |
| ПКМ | прицел снайперки (AWM, Scout) |
| 1 / 2 / 3 / 4 | основное оружие / пистолет / нож / гранаты (повторно 4 — сменить гранату) |
| B | меню закупки |
| R | перезарядка |
| E | поставить / обезвредить бомбу |
| Q | прошлое оружие |
| Tab | таблица счёта |

## Режимы и карты

- **Bomb** — 5v5, до 7 побед, смена сторон после 6 раундов, экономика как в CS.
- **Team DM** и **Duel** — без экономики, оружие выбирается в меню закупки бесплатно.
- Карты: **Bazaar** (глиняный город) и **Harbor** (порт с контейнерами), 120×120 м.

## Ассеты и лицензии

Все внешние ассеты распространяются под лицензией **CC0** (общественное достояние).

| Что | Откуда | Папка |
|---|---|---|
| Бойцы с анимациями (Character Soldier, Character Enemy) и предметы (ящики, бочки, мешки, шины, коробки, баллоны, поддоны, доски, бак, контейнер) | [Quaternius — Toon Shooter Game Kit](https://quaternius.com/packs/toonshootergamekit.html), файлы с [poly.pizza](https://poly.pizza) | `assets/models/` |
| Текстуры: Plaster001, PavingStones130, Concrete034, Asphalt025C, Wood099, CorrugatedSteel005 | [ambientCG](https://ambientcg.com) | `assets/textures/` |
| Звуки выстрелов (AK-47, AR-15, Walther PPQ, 1911, PPSh, Mossberg, Mosin Nagant, Tikka) | [The Free Firearm Sound Library](https://opengameart.org/content/the-free-firearm-sound-library) | `assets/sounds/` |

Оружие от первого лица, эффекты, гранаты и остальные звуки сделаны в коде.
