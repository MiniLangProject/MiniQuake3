# Lightning Gun material resolution (2026-11-30)

## Cause

The original `cgame.qvm` registers `lightningBoltNew`. The installed Retail
`pak0.pk3` defines only `lightningBolt` in `scripts/gfx.shader` and has no
same-name image for `lightningBoltNew`. The QVM scene material resolver kept
the registered handle but produced a material with no stages. The scene batch
still submitted its beam geometry, so it appeared as dark, untextured polygons.

## Change

When a registered `lightningBoltNew` has neither a script definition nor a
usable direct image, the scene material resolver loads the existing
`lightningBolt` shader stages. It retains the QVM's registered material name
and handle for stable binding and shader-remap behavior. A mod's own
`lightningBoltNew` shader or direct image remains authoritative.

The Retail shader has two additive `GL_ONE GL_ONE` passes, each with UV scale
and scroll. Its `gfx/misc/lightning3.tga` reference resolves to the shipped
`gfx/misc/lightning3.jpg` through the existing image loader.

## Verification

Run `python scripts/test_qvm_lightning_retail.py --data-root build` with Retail
`build/baseq3/pak0.pk3`. The test uses the real archive and submits a triangle
through `qvm_scene_materials.buildIndexed`; it also checks stable refresh,
mod-supplied shader precedence, and the missing-assets case.

Before the fix, the test failed at `lightning geometry resolves through the
registered shader handle`. After the fix:

```
PASS: 10 Retail lightning material contracts
```

This verifies the material path. A live visual check of the beam in combat is
still useful after the new executable is built.
