"""Show the opening globe while EU4 is still dismissing the loading tip."""
from caesar_style import _once, _span


# country_selection_panel exists before mainmenu and survives into selection.
# Reuse the non-looping reveal, not the permanent background. CENTER_UP lets
# the vertex shader distinguish the two instances independently of UI scale.
_ANCHOR = '\t\twindowType = {\n\t\t\tname ="multiplayer_menu"'
_INTRO = '''        # Draw beneath all menu controls, before the upper-left panel appears.
        iconType = {
            name = "CMG_MenuEarthLeadIn"
            spriteType = "GFX_AETHER_MENU_INTRO"
            position = { x=0 y=0 }
            Orientation = "CENTER_UP"
            alwaystransparent = yes
        }

'''
_PHASE = "            o.vPhase = saturate(Offset.x);"
_LEAD_IN = """
            // CENTER_UP is near x=0 in clip space, UPPER_LEFT near x=-1.
            if (o.vOwnerNdc.x > -0.5f)
            {
                // EU4 1.37.5 hands over at ~2.8 s. Match frame zero by
                // 2.5 s and retire the entire quad at 3.2 s (30 fps).
                if (o.vPhase >= 96.0f / 256.0f)
                    o.vPosition = float4(2, 2, 0, 1);
                o.vPhase = min(0.0f, o.vPhase * (256.0f / 75.0f) - 1.0f);
            }"""
_VISIBILITY = """// Stay opaque through the 300 ms logo entrance. After that
            // follow the panel out so it never covers the country map.
            float visible = v.vPhase < 9.0f / 256.0f ? 1.0f : AG_MenuVisibility(v);"""
_SCALE = """float approach = smoothstep(0.0f, 1.0f, -v.vPhase);
                float cameraScale = lerp(0.70f, 1.0f, settle) - 0.07f * approach;"""


def apply(mod):
    gui = mod/"interface/frontend.gui"
    shader = mod/"gfx/FX/aether_menu_intro.shader"
    layout = _once(gui.read_text("latin1"), _ANCHOR, _INTRO + _ANCHOR)
    code = _once(shader.read_text("latin1"), _PHASE, _PHASE + _LEAD_IN)
    code = _once(code, "float visible = AG_MenuVisibility(v);", _VISIBILITY)
    code = _once(code, "float cameraScale = lerp(0.70f, 1.0f, settle);", _SCALE)
    for path, text in ((gui, layout), (shader, code)):
        newline = "\r\n" if b"\r\n" in path.read_bytes() else "\n"
        path.write_bytes(text.replace("\n", newline).encode("latin1"))


def check(mod):
    layout = (mod/"interface/frontend.gui").read_text("latin1")
    before_menu = _span(layout, 'name ="country_selection_panel"', 'name ="mainmenu"')
    if (layout.count("CMG_MenuEarthLeadIn") != 1 or _INTRO + _ANCHOR not in before_menu
            or layout.count('spriteType = "GFX_AETHER_MENU_INTRO"') != 2):
        raise ValueError("Expected one early globe and one menu reveal")
    sprites = (mod/"interface/aether_menu.gfx").read_text("latin1")
    reveal = _span(sprites, 'name = "GFX_AETHER_MENU_INTRO"', "}")
    fields = {line.strip() for line in reveal.splitlines()}
    if not {"noOfFrames = 256", "animation_rate_fps = 30", "looping = no",
            "play_on_show = yes", 'effectFile = "gfx/FX/aether_menu_intro.lua"'} <= fields:
        raise ValueError("Check the one-shot intro clock before changing the handoff")
    code = (mod/"gfx/FX/aether_menu_intro.shader").read_text("latin1")
    if not all(block in code for block in (_PHASE + _LEAD_IN, _VISIBILITY, _SCALE)):
        raise ValueError("Missing opening globe or its country selection cutoff")
