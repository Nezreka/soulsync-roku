' preview.brs: every skin's page as a list, for tools/skins/preview.mjs to draw.
' run by it through the desktop harness; one line of json per skin.

sub main()
    set = ParseJson(ReadAsciiFile("pkg:/pieces.json"))
    cover = { main: [190, 70, 60, 1.0], accent: [70, 140, 200, 1.0] }
    levels = []
    for i = 0 to 75
        levels.Push(0.35 + 0.3 * sin(i * 0.4) + 0.3 * sin(i * 0.13) * sin(i * 0.13))
    end for
    for each s in skShelf(ParseJson(ReadAsciiFile("pkg:/shelf.json")))
        look = skLook(s, cover)
        song = { title: "Midnight City", artist: "M83", sec: 244, levels: levels }
        st = skMotion()
        st.sec = 244
        if s.stage = "globe" then skSnow(st, 44)
        gear = skGear(s.stage, set.places)
        if gear.every > 0.0 or gear.needles
            for i = 1 to 60
                skStep(st, s.stage, 0.05, true, 0.4, 0.6, gear)
            end for
        end if
        st.at = 0.4
        st.off = false
        back = []
        for each c in look.back
            back.Push(skHex(c))
        end for
        print "SKIN " + FormatJson({ id: s.id, stage: s.stage, font: s.font, kind: s.back.kind, dim: s.back.dim, back: back, grain: s.back.grain, ground: skHex(look.ground), ink: skHex(look.ink), accent: skHex(look.accent), corner: s.corner, nodes: skStage(look, song, set), pose: skPose(s.stage, st, set) })
    end for
end sub
