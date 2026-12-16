#!/usr/bin/env python3
"""Draws the Copland theme's 16 px menu pictures: four D11E4 has no decoded original for, and the
computer and the folder for a 1x screen, where every second pixel of the 32 px originals is lost.
Own drawings for RetroMac, not Apple's: run from the repository's root to write them again."""
from PIL import Image

INK = {'#': (0, 0, 0), 'w': (255, 255, 255), 'g': (221, 221, 221), 'm': (153, 153, 153),
       'l': (204, 204, 255), 'b': (153, 153, 255), 't': (51, 153, 153), 'r': (221, 0, 0)}

ICONS = {
    'menu-computer': [
        "...##########...", "..#wwwwwwwwwm#..", "..#w#######gm#..", "..#w#lllll#gm#..", "..#w#lllll#gm#..", "..#w#lllll#gm#..",
        "..#w#lllll#gm#..", "..#w#######gm#..", "..#wggggggggm#..", "..#wrggg####m#..", "..#wggggggggm#..", "..#mmmmmmmmmm#..",
        "..############..", "...#gggggggg#...", "...##########...", "................"],
    'menu-folder': [
        "................", "..#####.........", ".#lllll#........", "#lllllll#######.", "#wwwwwwwwwwwwwb#", "#wlllllllllllbb#",
        "#wlllllllllllbb#", "#wlllllllllllbb#", "#wlllllllllllbb#", "#wlllllllllllbb#", "#wlllllllllllbb#", "#wlllllllllllbb#",
        "#bbbbbbbbbbbbbb#", ".##############.", "................", "................"],
    'menu-calculator': [
        "................", "...##########...", "...#wwwwwwwm#...", "...#w######m#...", "...#w#tttt#m#...", "...#w######m#...",
        "...#wggggggm#...", "...#w#g#g#gm#...", "...#wggggggm#...", "...#w#g#g#gm#...", "...#wggggggm#...", "...#w#g#g#gm#...",
        "...#wggggggm#...", "...#mmmmmmmm#...", "...##########...", "................"],
    'menu-settings': [
        "................", "################", "#wwwwwwwwwwwwww#", "#wggggggggggggm#", "#wggg###ggggggm#", "#w###lbl######m#",
        "#wggg###ggggggm#", "#wggggggggggggm#", "#wgggggggg###gm#", "#w########lbl#m#", "#wgggggggg###gm#", "#wggggggggggggm#",
        "#mmmmmmmmmmmmmm#", "################", "................", "................"],
    'menu-recent-apps': [
        ".......#........", "......#w#.......", ".....#www#......", "....#wwwww#.....", "...#wwwwwww#....", "..#wwbbbbbww#...",
        ".#wwwbbbbbwww#..", "#wwwwwwwwwwwww#.", ".#wwwbbb..####..", "..#wwww..#wwww#.", "...#ww..#ww#www#", "....#w..#ww#www#",
        ".....#..#ww###w#", "........#wwwwww#", ".........#wwww#.", "..........####.."],
    'menu-recent-docs': [
        ".#########......", ".#wwwwwww##.....", ".#wwwwwww#g#....", ".#wwwwwww####...", ".#wmmmmmwwww#...", ".#wwwwwwwwww#...",
        ".#wmmmmmmmmw#...", ".#wwwwwwwwww#...", ".#wmmmmm..####..", ".#wwwww..#wwww#.", ".#wmmm..#ww#www#", ".#wwww..#ww#www#",
        ".#wmmm..#ww###w#", ".#wwww..#wwwwww#", ".######..#wwww#.", "..........####.."],
}
for name, rows in ICONS.items():
    assert len(rows) == 16 and all(len(r) == 16 for r in rows), (name, [len(r) for r in rows])
    im = Image.new('RGBA', (16, 16), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c != '.':
                im.putpixel((x, y), INK[c] + (255,))
    im.save(f'Resources/Themes/MacOS8-Copland.retromactheme/icons/{name}.png')
