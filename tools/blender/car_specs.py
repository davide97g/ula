"""Shape specifications for the Neon Run cars (all original designs).

Units: metres, Blender space (Z up, front -Y, left +X, origin between the axles on the ground).
Curves are (y, value) knots interpolated with monotone cubics.

Band rows (bottom -> top): 0 flange, 1 edge, 2-4 edge rounding, 5-11 mid rows (targets
rows_front / rows_side / rows_rear), 12-17 shoulder fillet. Row 5 is the skirt top line,
row 8 the bumper top line. Face row r spans rows r..r+1.
Regions: pf = distance along the top outline from the front centre, pr = from the rear centre.
"""

SPECS = {}

# --------------------------------------------------------------------------------------
# RAIJIN - long-hood rear-drive 2+2 coupe, fastback, drift car
# --------------------------------------------------------------------------------------
SPECS["raijin"] = dict(
    paint="#1f4fa3",
    wb=2.56, of=0.97, orr=0.94,
    wheel_r=0.320, tire_w=0.225, rim_r=0.2286, track_half=0.752, disc_r=0.165,
    arch_r=0.352, arch_lift=0.012, flare=[0.010, 0.026], flare_w=0.17,
    width=[(-2.25, 0.80), (-1.95, 0.858), (-1.28, 0.876), (-0.4, 0.864), (0.5, 0.868), (1.28, 0.884),
           (1.95, 0.872), (2.22, 0.84)],
    nose_len=0.50, nose_p=2.6, tail_len=0.36, tail_p=2.9,
    bot=[(-2.25, 0.17), (-1.85, 0.152), (-1.2, 0.142), (1.2, 0.142), (1.85, 0.2), (2.22, 0.25)],
    shoulder=[(-2.25, 0.628), (-2.05, 0.64), (-1.75, 0.675), (-1.3, 0.735), (-0.8, 0.785), (-0.4, 0.812),
              (0.4, 0.835), (1.2, 0.865), (1.8, 0.885), (2.22, 0.876)],
    crown=[(-2.27, 0.0), (-2.1, 0.022), (-1.4, 0.034), (-0.6, 0.024), (-0.3, 0.0), (1.55, 0.0), (1.9, 0.018),
           (2.22, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.27, -0.012), (0.36, -0.004), (0.46, 0.0), (0.58, 0.0),
              (0.66, -0.004), (0.705, -0.008), (0.735, -0.016), (0.80, -0.03), (0.95, -0.05)],
    front_sec=[(0.14, -0.025), (0.2, 0.0), (0.28, 0.005), (0.36, -0.004), (0.44, -0.03), (0.52, -0.07),
               (0.64, -0.13)],
    rear_sec=[(0.2, -0.05), (0.3, -0.012), (0.42, 0.0), (0.55, 0.0), (0.66, -0.008), (0.82, -0.026),
              (0.95, -0.045)],
    fillet=0.05, round_b=0.03,
    rows_side=[0.24, 0.33, 0.43, 0.52, 0.6, 0.665, 0.715],
    rows_front=[0.215, 0.27, 0.34, 0.405, 0.44, 0.475, 0.505],
    rows_front_slope=[0, 0, 0, 0, 0.05, 0.045, 0.03],
    rows_rear=[0.31, 0.38, 0.46, 0.54, 0.61, 0.665, 0.73],
    rows_rear_slope=[0, 0, 0, 0, 0.0, 0.0, 0.0],
    hood_x=0.62, y_cowl=-0.53, y_force=[], door_y=[-0.36, 0.86], trunk_y=1.84, trunk_x=0.6,
    handle_z=0.74, fuel_z=0.76, fuel_dy=0.5,
    regions=dict(
        hl=(0.38, 0.14), hl_rows=(10, 15), hl_proj=(0.3, 0.6),
        grille=(0.22,), grille_rows=(9, 11),
        tl=(0.24, 0.10), tl_rows=(10, 14), tl_bars=(0.36, 0.68), rev_w=0.09,
        garnish=(0.24,), garnish_rows=(11, 13), plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=dict(
        bf=[dict(fwd=0.0, down=0.0, intakes=[(0.0, 0.34, 6, 8)], slats=True),
            dict(fwd=0.025, down=0.02, intakes=[(0.0, 0.38, 6, 8)], slats=True, splitter=0.03),
            dict(fwd=0.035, down=0.03, intakes=[(0.0, 0.42, 5, 8), (0.55, 0.72, 5, 7)], slats=True, splitter=0.05,
                 canards=1, canard_rows=(7.0, 7.0)),
            dict(fwd=0.05, down=0.045, intakes=[(0.0, 0.46, 5, 8), (0.56, 0.84, 5, 8)], slats=True, splitter=0.075,
                 ends=True, canards=2, canard_rows=(6.4, 7.8))],
        br=[dict(fwd=0.0, down=0.0, vents=[], black=[(0.0, 0.5, 1, 5)]),
            dict(fwd=0.0, down=0.015, vents=[], black=[(0.0, 0.56, 1, 5)], fins=3, fin_h=0.06, span=0.5),
            dict(fwd=0.012, down=0.03, vents=[(0.72, 0.92, 6, 8)], black=[(0.0, 0.62, 1, 5)], fins=5, fin_h=0.08,
                 span=0.7),
            dict(fwd=0.02, down=0.045, vents=[(0.68, 0.98, 5, 8)], black=[(0.0, 0.66, 1, 5)], fins=7, fin_h=0.11,
                 span=0.9)],
        sk=[dict(out=0.0, down=0.0),
            dict(out=0.012, down=0.015),
            dict(out=0.02, down=0.028, blade=0.018),
            dict(out=0.03, down=0.04, blade=0.026, vents=[(0.62, 0.86, 2, 5)])],
        hood=[dict(),
              dict(vents=[(0.16, 0.42, -1.3, -0.98, 6)]),
              dict(bulge=0.032, scoop=(0.36, 0.07, 0.55))],
    ),
    spoiler=dict(
        lip=dict(y=2.13, w=0.6, len=0.07, h=0.03, sweep=0.1, kick=0.012),
        duck=dict(y=2.13, w=0.66, len=0.2, h=0.07, sweep=0.12, kick=0.03),
        wing3=dict(y=2.0, mounts=0.42, h=0.16, span=1.3, chord=0.2, aoa=6, mat="Paint"),
        wing4=dict(y=1.98, mounts=0.5, h=0.30, span=1.62, chord=0.28, aoa=8, mat="Trim", ep_mat="Paint", ep_down=0.05),
        wing5=dict(y=1.96, mounts=0.5, h=0.36, span=1.5, chord=0.26, aoa=7, gap=0.11, mat="Paint", ep_mat="Trim",
                   ep_down=0.05),
    ),
    cabin=dict(
        y_wb=-0.43, wb_len=0.22, wb_p=2.2, base_w=[(-0.5, 0.70), (0.0, 0.752), (0.9, 0.762), (1.7, 0.70)],
        y_rb=1.80, rb_len=0.32, rb_p=2.4,
        y_wt=0.34, wt_len=0.16, wt_p=2.2, roof_w=[(0.3, 0.56), (0.6, 0.6), (0.95, 0.585)],
        y_rt=1.02, rt_len=0.22, rt_p=2.2,
        roof=[(0.3, 1.235), (0.55, 1.262), (0.75, 1.265), (1.0, 1.245)], roof_crown=0.022,
        fA=0.07, fB=0.43, fC=0.70, rear_c=0.12, bulge=0.018, ws_bulge=0.03, seat_dy=0.98,
    ),
)


# --------------------------------------------------------------------------------------
# KAZE - compact 3-door hatchback, FWD, short overhangs, cheeky
# --------------------------------------------------------------------------------------
SPECS["kaze"] = dict(
    paint="#e3a90b",
    wb=2.50, of=0.83, orr=0.69,
    wheel_r=0.310, tire_w=0.205, rim_r=0.2159, track_half=0.745, disc_r=0.15,
    arch_r=0.342, arch_lift=0.01, flare=[0.014, 0.014], flare_w=0.15,
    width=[(-2.08, 0.78), (-1.8, 0.85), (-1.25, 0.872), (0.0, 0.866), (1.25, 0.874), (1.65, 0.862), (1.94, 0.836)],
    nose_len=0.44, nose_p=2.35, tail_len=0.2, tail_p=3.6,
    bot=[(-2.08, 0.18), (-1.75, 0.16), (-1.2, 0.15), (1.2, 0.15), (1.6, 0.19), (1.94, 0.25)],
    shoulder=[(-2.08, 0.66), (-1.9, 0.672), (-1.55, 0.725), (-1.15, 0.79), (-0.8, 0.84), (-0.3, 0.875),
              (0.6, 0.905), (1.3, 0.93), (1.94, 0.945)],
    crown=[(-2.1, 0.0), (-1.92, 0.02), (-1.3, 0.03), (-0.95, 0.012), (-0.78, 0.0), (1.94, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.27, -0.012), (0.36, -0.004), (0.46, 0.0), (0.6, 0.0),
              (0.7, -0.006), (0.755, -0.01), (0.785, -0.02), (0.88, -0.036), (1.0, -0.055)],
    front_sec=[(0.15, -0.03), (0.21, 0.0), (0.3, 0.008), (0.4, 0.0), (0.48, -0.025), (0.56, -0.062),
               (0.66, -0.115)],
    rear_sec=[(0.2, -0.045), (0.3, -0.01), (0.42, 0.0), (0.6, 0.0), (0.75, -0.01), (0.9, -0.022), (1.0, -0.03)],
    fillet=0.05, round_b=0.03,
    blend_f=(0.26, 0.38), blend_r=(0.2, 0.3),
    rows_side=[0.24, 0.33, 0.43, 0.52, 0.6, 0.68, 0.755],
    rows_front=[0.22, 0.28, 0.35, 0.42, 0.455, 0.49, 0.525],
    rows_front_slope=[0, 0, 0, 0, 0.0, 0.03, 0.03],
    rows_rear=[0.31, 0.38, 0.46, 0.55, 0.63, 0.71, 0.78],
    hood_x=0.56, y_cowl=-0.84, door_y=[-0.66, 0.46],
    handle_z=0.78, fuel_z=0.78, fuel_dy=0.42,
    regions=dict(
        hl=(0.40, 0.17), hl_rows=(9, 15), hl_proj=(0.28, 0.6),
        grille=(0.26,), grille_rows=(9, 12), grille_slat_mat="Chrome",
        tl=(0.46, 0.15), tl_rows=(9, 15), tl_bars=(0.3, 0.62), rev_w=0.07,
        plate=(0.25,), plate_rows=(6, 8), garnish=(0.46,), garnish_rows=(11, 13), garnish_mat=None,
        exh=(0.42, 0.58), exh_rows=(1, 6),
    ),
    kit=dict(
        bf=[dict(fwd=0.0, down=0.0, intakes=[(0.0, 0.40, 6, 8)], slats=True),
            dict(fwd=0.02, down=0.02, intakes=[(0.0, 0.42, 6, 8)], slats=True, splitter=0.028),
            dict(fwd=0.03, down=0.03, intakes=[(0.0, 0.44, 5, 8), (0.56, 0.72, 5, 7)], slats=True, splitter=0.045,
                 canards=1, canard_rows=(7.0, 7.0)),
            dict(fwd=0.045, down=0.042, intakes=[(0.0, 0.46, 5, 8), (0.55, 0.8, 5, 8)], slats=True, splitter=0.07,
                 ends=True, canards=2, canard_rows=(6.4, 7.8))],
        br=[dict(fwd=0.0, down=0.0, vents=[], black=[(0.0, 0.46, 1, 5)]),
            dict(fwd=0.0, down=0.015, vents=[], black=[(0.0, 0.52, 1, 5)], fins=3, fin_h=0.06, span=0.46),
            dict(fwd=0.012, down=0.03, vents=[(0.66, 0.86, 6, 8)], black=[(0.0, 0.58, 1, 5)], fins=5, fin_h=0.08,
                 span=0.66),
            dict(fwd=0.02, down=0.042, vents=[(0.64, 0.92, 5, 8)], black=[(0.0, 0.62, 1, 5)], fins=7, fin_h=0.1,
                 span=0.84)],
        sk=[dict(out=0.0, down=0.0),
            dict(out=0.012, down=0.015),
            dict(out=0.02, down=0.026, blade=0.018),
            dict(out=0.03, down=0.038, blade=0.024, vents=[(0.5, 0.78, 2, 5)])],
        hood=[dict(),
              dict(vents=[(0.14, 0.38, -1.62, -1.32, 5)]),
              dict(bulge=0.028, scoop=(0.32, 0.065, 0.5))],
    ),
    spoiler=dict(
        lip=dict(roof=True, w=0.56, len=0.12, h=0.028, kick=0.05),
        duck=dict(roof=True, w=0.6, len=0.2, h=0.05, kick=0.13, plates=True),
        wing3=dict(y=1.82, mounts=0.38, h=0.2, span=1.28, chord=0.19, aoa=6, mat="Paint"),
        wing4=dict(y=1.82, mounts=0.46, h=0.34, span=1.56, chord=0.26, aoa=8, mat="Trim", ep_mat="Paint", ep_down=0.05),
        wing5=dict(y=1.81, mounts=0.46, h=0.38, span=1.48, chord=0.24, aoa=7, gap=0.1, mat="Paint", ep_mat="Trim",
                   ep_down=0.05),
    ),
    cabin=dict(
        y_wb=-0.74, wb_len=0.2, wb_p=2.2, base_w=[(-0.8, 0.70), (-0.2, 0.752), (1.0, 0.765), (1.75, 0.735)],
        y_rb=1.76, rb_len=0.16, rb_p=3.0,
        y_wt=0.05, wt_len=0.16, wt_p=2.2, roof_w=[(0.0, 0.59), (0.8, 0.63), (1.4, 0.6)],
        y_rt=1.44, rt_len=0.2, rt_p=2.6,
        roof=[(0.0, 1.3), (0.35, 1.335), (0.9, 1.332), (1.42, 1.29)], roof_crown=0.02,
        fA=0.07, fB=0.42, fC=0.75, rear_c=0.10, bulge=0.016, ws_bulge=0.028, seat_dy=0.9,
    ),
)


# --------------------------------------------------------------------------------------
# SHIDEN - wide, muscular AWD GT coupe with blistered arches
# --------------------------------------------------------------------------------------
SPECS["shiden"] = dict(
    paint="#59616b",
    wb=2.64, of=0.96, orr=0.95,
    wheel_r=0.326, tire_w=0.245, rim_r=0.2286, track_half=0.79, disc_r=0.17,
    arch_r=0.358, arch_lift=0.012, flare=[0.062, 0.07], flare_w=0.25,
    width=[(-2.28, 0.79), (-2.0, 0.835), (-1.32, 0.852), (0.0, 0.85), (1.32, 0.852), (2.0, 0.84), (2.27, 0.81)],
    nose_len=0.44, nose_p=3.1, tail_len=0.28, tail_p=3.6,
    bot=[(-2.28, 0.17), (-1.9, 0.155), (-1.3, 0.145), (1.3, 0.145), (1.9, 0.2), (2.27, 0.25)],
    shoulder=[(-2.28, 0.655), (-2.1, 0.668), (-1.75, 0.715), (-1.3, 0.775), (-0.8, 0.825), (-0.4, 0.85),
              (0.4, 0.872), (1.2, 0.9), (1.8, 0.925), (2.27, 0.92)],
    crown=[(-2.3, 0.0), (-2.12, 0.026), (-1.4, 0.05), (-0.85, 0.036), (-0.55, 0.0), (1.6, 0.0), (1.95, 0.02),
           (2.27, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.03), (0.26, -0.018), (0.34, -0.014), (0.44, -0.012), (0.52, -0.006),
              (0.6, 0.0), (0.68, 0.0), (0.71, -0.003), (0.74, -0.014), (0.82, -0.028), (0.95, -0.05)],
    front_sec=[(0.14, -0.02), (0.2, 0.0), (0.3, 0.004), (0.42, 0.0), (0.5, -0.02), (0.58, -0.05),
               (0.68, -0.09)],
    rear_sec=[(0.2, -0.05), (0.3, -0.012), (0.42, 0.0), (0.56, 0.0), (0.66, -0.008), (0.82, -0.024),
              (0.95, -0.042)],
    fillet=0.045, round_b=0.03,
    rows_side=[0.24, 0.33, 0.43, 0.52, 0.61, 0.675, 0.725],
    rows_front=[0.215, 0.27, 0.35, 0.415, 0.45, 0.485, 0.515],
    rows_front_slope=[0, 0, 0, 0, 0.07, 0.07, 0.05],
    rows_rear=[0.31, 0.38, 0.46, 0.55, 0.62, 0.69, 0.755],
    hood_x=0.6, y_cowl=-0.68, door_y=[-0.5, 0.84], trunk_y=1.8, trunk_x=0.6,
    handle_z=0.75, fuel_z=0.76, fuel_dy=0.5,
    regions=dict(
        hl=(0.42, 0.12), hl_rows=(10, 15), hl_proj=(0.3, 0.62),
        grille=(0.36,), grille_rows=(8, 11), grille_depth=0.06,
        tl=(0.40, 0.13), tl_rows=(9, 15), tl_bars=(0.3, 0.55, 0.8), rev_w=0.07,
        garnish=(0.40,), garnish_rows=(11, 13), garnish_mat=None,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=dict(
        bf=[dict(fwd=0.0, down=0.0, intakes=[(0.0, 0.3, 5, 7), (0.5, 0.68, 5, 7)], slats=True),
            dict(fwd=0.025, down=0.022, intakes=[(0.0, 0.36, 5, 7), (0.5, 0.7, 5, 7)], slats=True, splitter=0.035),
            dict(fwd=0.035, down=0.032, intakes=[(0.0, 0.42, 5, 8), (0.54, 0.76, 5, 8)], slats=True, splitter=0.055,
                 canards=1, canard_rows=(7.0, 7.0)),
            dict(fwd=0.05, down=0.046, intakes=[(0.0, 0.46, 4, 8), (0.55, 0.86, 4, 8)], slats=True, splitter=0.08,
                 ends=True, canards=2, canard_rows=(6.4, 7.8))],
        br=[dict(fwd=0.0, down=0.0, vents=[], black=[(0.0, 0.5, 1, 5)]),
            dict(fwd=0.0, down=0.016, vents=[], black=[(0.0, 0.56, 1, 5)], fins=3, fin_h=0.06, span=0.5),
            dict(fwd=0.012, down=0.03, vents=[(0.72, 0.94, 6, 8)], black=[(0.0, 0.62, 1, 5)], fins=5, fin_h=0.085,
                 span=0.72),
            dict(fwd=0.02, down=0.046, vents=[(0.68, 1.0, 5, 8)], black=[(0.0, 0.66, 1, 5)], fins=7, fin_h=0.115,
                 span=0.92)],
        sk=[dict(out=0.0, down=0.0),
            dict(out=0.014, down=0.015),
            dict(out=0.024, down=0.03, blade=0.02),
            dict(out=0.034, down=0.042, blade=0.028, vents=[(0.64, 0.9, 2, 5)])],
        hood=[dict(),
              dict(vents=[(0.14, 0.44, -1.45, -1.05, 7)]),
              dict(bulge=0.036, scoop=(0.4, 0.075, 0.6))],
    ),
    spoiler=dict(
        lip=dict(y=2.16, w=0.62, len=0.07, h=0.03, sweep=0.1, kick=0.012),
        duck=dict(y=2.16, w=0.68, len=0.22, h=0.075, sweep=0.12, kick=0.03),
        wing3=dict(y=2.03, mounts=0.44, h=0.17, span=1.36, chord=0.21, aoa=6, mat="Paint"),
        wing4=dict(y=2.0, mounts=0.52, h=0.31, span=1.7, chord=0.3, aoa=8, mat="Trim", ep_mat="Paint", ep_down=0.05),
        wing5=dict(y=1.99, mounts=0.52, h=0.37, span=1.58, chord=0.27, aoa=7, gap=0.11, mat="Paint", ep_mat="Trim",
                   ep_down=0.05),
    ),
    cabin=dict(
        y_wb=-0.6, wb_len=0.22, wb_p=2.2, base_w=[(-0.65, 0.71), (0.0, 0.752), (0.9, 0.758), (1.7, 0.71)],
        y_rb=1.74, rb_len=0.26, rb_p=2.6,
        y_wt=0.22, wt_len=0.16, wt_p=2.2, roof_w=[(0.2, 0.58), (0.6, 0.62), (1.25, 0.6)],
        y_rt=1.3, rt_len=0.2, rt_p=2.4,
        roof=[(0.2, 1.285), (0.5, 1.315), (0.9, 1.318), (1.28, 1.295)], roof_crown=0.022,
        fA=0.07, fB=0.44, fC=0.62, rear_c=0.14, bulge=0.018, ws_bulge=0.03, seat_dy=1.0, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# HIBANA - tiny, light rear-drive coupe: low wedge nose with pop-up headlights, round hips,
# short tail. Two seats.
# --------------------------------------------------------------------------------------
SPECS["hibana"] = dict(
    paint="#c8102e",
    wb=2.30, of=0.74, orr=0.66,
    wheel_r=0.300, tire_w=0.195, rim_r=0.2032, track_half=0.70, disc_r=0.14,
    arch_r=0.33, arch_lift=0.012, flare=[0.018, 0.034], flare_w=0.16,
    width=[(-1.89, 0.74), (-1.62, 0.80), (-1.15, 0.825), (-0.3, 0.818), (0.5, 0.822), (1.15, 0.842),
           (1.6, 0.83), (1.81, 0.80)],
    nose_len=0.48, nose_p=2.5, tail_len=0.26, tail_p=3.2,
    bot=[(-1.89, 0.17), (-1.6, 0.15), (-1.0, 0.135), (1.0, 0.135), (1.5, 0.18), (1.81, 0.235)],
    shoulder=[(-1.89, 0.55), (-1.7, 0.587), (-1.45, 0.648), (-1.15, 0.70), (-0.8, 0.716), (-0.3, 0.73),
              (0.4, 0.75), (1.0, 0.768), (1.5, 0.784), (1.81, 0.778)],
    crown=[(-1.91, 0.0), (-1.75, 0.016), (-1.2, 0.026), (-0.6, 0.018), (-0.35, 0.0), (1.2, 0.0), (1.5, 0.014),
           (1.81, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.26, -0.012), (0.34, -0.004), (0.42, 0.0), (0.52, 0.0),
              (0.6, -0.006), (0.65, -0.012), (0.69, -0.022), (0.75, -0.036), (0.9, -0.055)],
    front_sec=[(0.14, -0.02), (0.2, 0.0), (0.27, 0.004), (0.34, -0.006), (0.41, -0.03), (0.48, -0.065),
               (0.58, -0.12)],
    rear_sec=[(0.2, -0.05), (0.3, -0.012), (0.42, 0.0), (0.54, 0.0), (0.63, -0.008), (0.74, -0.024),
              (0.9, -0.045)],
    fillet=0.05, round_b=0.03,
    rows_side=[0.23, 0.31, 0.40, 0.48, 0.55, 0.61, 0.655],
    rows_front=[0.205, 0.255, 0.31, 0.355, 0.39, 0.42, 0.45],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.03, 0.02],
    rows_rear=[0.30, 0.37, 0.45, 0.53, 0.60, 0.655, 0.70],
    hood_x=0.6, y_cowl=-0.40, door_y=[-0.25, 0.62], trunk_y=1.44, trunk_x=0.56,
    handle_z=0.66, fuel_z=0.66, fuel_dy=0.42,
    popups=[dict(x0=0.35, x1=0.6, y0=-1.57, y1=-1.42, depth=0.068)],
    regions=dict(
        hl=(0.42, 0.1), hl_rows=(11, 13), hl_proj=(),
        grille=(0.2,), grille_rows=(9, 11),
        tl=(0.30, 0.12), tl_rows=(10, 14), tl_bars=(0.35, 0.7), rev_w=0.07,
        garnish=(0.30,), garnish_rows=(11, 13), garnish_mat=None, plate=(0.22,), plate_rows=(6, 8),
        exh=(0.40, 0.56), exh_rows=(1, 6),
    ),
    kit=dict(
        bf=[dict(fwd=0.0, down=0.0, intakes=[(0.0, 0.36, 6, 8)], slats=True),
            dict(fwd=0.02, down=0.018, intakes=[(0.0, 0.40, 6, 8)], slats=True, splitter=0.028),
            dict(fwd=0.03, down=0.028, intakes=[(0.0, 0.40, 5, 8), (0.5, 0.66, 5, 7)], slats=True, splitter=0.045,
                 canards=1, canard_rows=(7.0, 7.0)),
            dict(fwd=0.045, down=0.04, intakes=[(0.0, 0.42, 5, 8), (0.5, 0.76, 5, 8)], slats=True, splitter=0.068,
                 ends=True, canards=2, canard_rows=(6.4, 7.8))],
        br=[dict(fwd=0.0, down=0.0, vents=[], black=[(0.0, 0.44, 1, 5)]),
            dict(fwd=0.0, down=0.014, vents=[], black=[(0.0, 0.5, 1, 5)], fins=3, fin_h=0.055, span=0.44),
            dict(fwd=0.012, down=0.028, vents=[(0.62, 0.82, 6, 8)], black=[(0.0, 0.56, 1, 5)], fins=5, fin_h=0.075,
                 span=0.62),
            dict(fwd=0.02, down=0.04, vents=[(0.6, 0.88, 5, 8)], black=[(0.0, 0.6, 1, 5)], fins=7, fin_h=0.1,
                 span=0.8)],
        sk=[dict(out=0.0, down=0.0),
            dict(out=0.012, down=0.014),
            dict(out=0.02, down=0.026, blade=0.018),
            dict(out=0.028, down=0.036, blade=0.024, vents=[(0.45, 0.7, 2, 5)])],
        hood=[dict(),
              dict(vents=[(0.1, 0.3, -1.2, -0.9, 5)]),
              dict(bulge=0.026, scoop=(0.3, 0.06, 0.45))],
    ),
    spoiler=dict(
        lip=dict(y=1.74, w=0.56, len=0.07, h=0.028, sweep=0.1, kick=0.012),
        duck=dict(y=1.74, w=0.6, len=0.18, h=0.065, sweep=0.12, kick=0.03),
        wing3=dict(y=1.6, mounts=0.4, h=0.15, span=1.22, chord=0.19, aoa=6, mat="Paint"),
        wing4=dict(y=1.58, mounts=0.46, h=0.28, span=1.5, chord=0.26, aoa=8, mat="Trim", ep_mat="Paint", ep_down=0.05),
        wing5=dict(y=1.56, mounts=0.46, h=0.34, span=1.42, chord=0.24, aoa=7, gap=0.1, mat="Paint", ep_mat="Trim",
                   ep_down=0.05),
    ),
    cabin=dict(
        y_wb=-0.30, wb_len=0.2, wb_p=2.2, base_w=[(-0.35, 0.64), (0.0, 0.69), (0.8, 0.70), (1.4, 0.64)],
        y_rb=1.38, rb_len=0.26, rb_p=2.4,
        y_wt=0.30, wt_len=0.15, wt_p=2.2, roof_w=[(0.3, 0.50), (0.6, 0.53), (0.88, 0.52)],
        y_rt=0.88, rt_len=0.2, rt_p=2.3,
        roof=[(0.3, 1.13), (0.5, 1.155), (0.7, 1.158), (0.88, 1.14)], roof_crown=0.02,
        fA=0.07, fB=0.55, fC=0.78, rear_c=0.12, bulge=0.016, ws_bulge=0.028, seat_dy=0.82, rear_seat=False,
        seat_h=0.8,
    ),
)


# --------------------------------------------------------------------------------------
# Shared helpers for the newer cars
# --------------------------------------------------------------------------------------
import copy as _copy  # noqa: E402


def _kit_from(src, hood):
    k = _copy.deepcopy(SPECS[src]["kit"])
    k["hood"] = hood
    return k


def _spoilers(y_tail, w=0.62, span=1.36, chord=0.21, mount=0.44):
    return dict(
        lip=dict(y=y_tail - 0.09, w=w, len=0.07, h=0.03, sweep=0.1, kick=0.012),
        duck=dict(y=y_tail - 0.09, w=w + 0.05, len=0.21, h=0.075, sweep=0.12, kick=0.03),
        wing3=dict(y=y_tail - 0.22, mounts=mount, h=0.16, span=span, chord=chord, aoa=6, mat="Paint"),
        wing4=dict(y=y_tail - 0.24, mounts=mount + 0.07, h=0.30, span=span + 0.32, chord=chord + 0.08, aoa=8,
                   mat="Trim", ep_mat="Paint", ep_down=0.05),
        wing5=dict(y=y_tail - 0.26, mounts=mount + 0.07, h=0.36, span=span + 0.2, chord=chord + 0.05, aoa=7,
                   gap=0.11, mat="Paint", ep_mat="Trim", ep_down=0.05),
    )


# --------------------------------------------------------------------------------------
# ARASHI - upright four-door AWD turbo sedan, rally-bred: boxy arches, big hood scoop
# --------------------------------------------------------------------------------------
SPECS["arashi"] = dict(
    paint="#1546a8",
    wb=2.64, of=0.92, orr=0.98,
    wheel_r=0.322, tire_w=0.235, rim_r=0.2286, track_half=0.765, disc_r=0.165,
    arch_r=0.356, arch_lift=0.014, flare=[0.034, 0.04], flare_w=0.2,
    width=[(-2.24, 0.80), (-1.98, 0.862), (-1.32, 0.88), (0.0, 0.872), (1.32, 0.88), (1.98, 0.868),
           (2.30, 0.835)],
    nose_len=0.36, nose_p=3.4, tail_len=0.24, tail_p=3.8,
    bot=[(-2.24, 0.19), (-1.9, 0.17), (-1.3, 0.155), (1.3, 0.155), (1.9, 0.2), (2.30, 0.26)],
    shoulder=[(-2.24, 0.69), (-2.05, 0.705), (-1.7, 0.75), (-1.3, 0.8), (-0.9, 0.845), (-0.6, 0.865),
              (0.4, 0.89), (1.3, 0.915), (1.9, 0.94), (2.30, 0.94)],
    crown=[(-2.26, 0.0), (-2.08, 0.02), (-1.5, 0.034), (-1.05, 0.022), (-0.8, 0.0), (1.66, 0.0), (1.95, 0.016),
           (2.30, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.27, -0.012), (0.36, -0.004), (0.46, 0.0), (0.62, 0.0),
              (0.72, -0.004), (0.77, -0.008), (0.8, -0.016), (0.88, -0.03), (1.0, -0.05)],
    front_sec=[(0.15, -0.02), (0.21, 0.0), (0.3, 0.006), (0.42, 0.0), (0.52, -0.016), (0.6, -0.04),
               (0.7, -0.08)],
    rear_sec=[(0.2, -0.045), (0.3, -0.01), (0.42, 0.0), (0.6, 0.0), (0.72, -0.006), (0.86, -0.02),
              (1.0, -0.036)],
    fillet=0.045, round_b=0.03,
    blend_f=(0.24, 0.36), blend_r=(0.2, 0.3),
    rows_side=[0.25, 0.34, 0.44, 0.53, 0.62, 0.7, 0.765],
    rows_front=[0.23, 0.29, 0.36, 0.43, 0.47, 0.51, 0.545],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.03, 0.02],
    rows_rear=[0.32, 0.39, 0.47, 0.56, 0.64, 0.71, 0.78],
    hood_x=0.6, y_cowl=-0.84, door_y=[-0.66, 0.22, 0.86], trunk_y=1.76, mudflaps=True, trunk_x=0.6,
    handle_z=0.8, fuel_z=0.8, fuel_dy=0.3,
    regions=dict(
        hl=(0.36, 0.13), hl_rows=(10, 15), hl_proj=(0.3, 0.64),
        grille=(0.30,), grille_rows=(9, 12), grille_depth=0.06,
        tl=(0.36, 0.15), tl_rows=(10, 15), tl_bars=(0.3, 0.6, 0.85), rev_w=0.08,
        garnish=(0.36,), garnish_rows=(12, 14), garnish_mat=None,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=_kit_from("shiden", [dict(scoop=(0.46, 0.085, 0.55)),
                             dict(vents=[(0.36, 0.56, -1.7, -1.4, 5)], scoop=(0.46, 0.085, 0.55)),
                             dict(bulge=0.03, scoop=(0.56, 0.1, 0.62))]),
    spoiler=_spoilers(2.30, w=0.64, span=1.36),
    cabin=dict(
        y_wb=-0.72, wb_len=0.22, wb_p=2.2, base_w=[(-0.75, 0.72), (0.0, 0.77), (1.0, 0.775), (1.66, 0.74)],
        y_rb=1.72, rb_len=0.18, rb_p=2.8,
        y_wt=-0.06, wt_len=0.14, wt_p=2.4, roof_w=[(0.0, 0.62), (0.6, 0.65), (1.2, 0.63)],
        y_rt=1.2, rt_len=0.16, rt_p=2.6,
        roof=[(-0.06, 1.39), (0.3, 1.418), (0.9, 1.42), (1.22, 1.40)], roof_crown=0.02,
        fA=0.07, fB=0.37, fC=0.71, rear_c=0.1, bulge=0.016, ws_bulge=0.026, seat_dy=0.88, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# TSURUGI - long, low, wide fastback, front-mid V8, rear drive: shark nose, huge rear hips,
# slim triple-projector lights and a full-width tail bar
# --------------------------------------------------------------------------------------
SPECS["tsurugi"] = dict(
    paint="#14141a",
    wb=2.80, of=1.0, orr=1.0,
    wheel_r=0.335, tire_w=0.255, rim_r=0.2413, track_half=0.80, disc_r=0.18,
    arch_r=0.366, arch_lift=0.01, flare=[0.05, 0.09], flare_w=0.22,
    width=[(-2.40, 0.78), (-2.1, 0.858), (-1.4, 0.885), (-0.3, 0.872), (0.6, 0.88), (1.4, 0.9),
           (2.1, 0.88), (2.40, 0.84)],
    nose_len=0.56, nose_p=2.4, tail_len=0.3, tail_p=3.4,
    bot=[(-2.40, 0.16), (-2.0, 0.145), (-1.4, 0.135), (1.4, 0.135), (2.0, 0.19), (2.40, 0.24)],
    shoulder=[(-2.40, 0.61), (-2.2, 0.638), (-1.85, 0.705), (-1.4, 0.77), (-0.9, 0.788), (-0.3, 0.80),
              (0.5, 0.815), (1.3, 0.848), (1.9, 0.868), (2.40, 0.866)],
    crown=[(-2.42, 0.0), (-2.22, 0.02), (-1.5, 0.036), (-0.7, 0.03), (-0.35, 0.0), (1.9, 0.0), (2.15, 0.016),
           (2.40, 0.0)],
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.27, -0.012), (0.36, -0.004), (0.46, 0.0), (0.56, 0.0),
              (0.63, -0.004), (0.68, -0.01), (0.72, -0.02), (0.78, -0.034), (0.92, -0.055)],
    front_sec=[(0.14, -0.022), (0.2, 0.0), (0.28, 0.006), (0.36, -0.004), (0.43, -0.03), (0.5, -0.068),
               (0.62, -0.13)],
    rear_sec=[(0.2, -0.05), (0.3, -0.012), (0.42, 0.0), (0.55, 0.0), (0.65, -0.008), (0.78, -0.024),
              (0.92, -0.045)],
    fillet=0.05, round_b=0.03,
    rows_side=[0.235, 0.32, 0.42, 0.5, 0.575, 0.635, 0.68],
    rows_front=[0.21, 0.26, 0.32, 0.38, 0.415, 0.45, 0.48],
    rows_front_slope=[0, 0, 0, 0, 0.05, 0.045, 0.03],
    rows_rear=[0.30, 0.37, 0.45, 0.53, 0.6, 0.66, 0.72],
    hood_x=0.64, y_cowl=-0.26, door_y=[-0.1, 1.02], trunk_y=2.08, trunk_x=0.62,
    handle_z=0.72, fuel_z=0.74, fuel_dy=0.52,
    regions=dict(
        hl=(0.40, 0.17), hl_rows=(11, 14), hl_proj=(0.22, 0.48, 0.74),
        grille=(0.34,), grille_rows=(8, 10), grille_depth=0.05,
        tl=(0.12, 0.1), tl_rows=(11, 14), tl_bars=(0.5,), rev_w=0.06,
        garnish=(0.12,), garnish_rows=(11, 14),
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.46, 0.64), exh_rows=(1, 6),
    ),
    kit=_kit_from("raijin", [dict(),
                             dict(vents=[(0.18, 0.46, -1.5, -1.05, 7)]),
                             dict(bulge=0.034, scoop=(0.4, 0.07, 0.55))]),
    spoiler=_spoilers(2.40, w=0.66, span=1.42, chord=0.22, mount=0.46),
    cabin=dict(
        y_wb=-0.16, wb_len=0.22, wb_p=2.2, base_w=[(-0.2, 0.70), (0.3, 0.75), (1.2, 0.765), (2.0, 0.68)],
        y_rb=2.02, rb_len=0.34, rb_p=2.4,
        y_wt=0.58, wt_len=0.16, wt_p=2.2, roof_w=[(0.58, 0.55), (0.85, 0.59), (1.12, 0.57)],
        y_rt=1.14, rt_len=0.22, rt_p=2.2,
        roof=[(0.58, 1.20), (0.8, 1.232), (0.98, 1.235), (1.16, 1.215)], roof_crown=0.022,
        fA=0.07, fB=0.40, fC=0.62, rear_c=0.12, bulge=0.018, ws_bulge=0.03, seat_dy=0.96, seat_h=0.92,
    ),
)


# --------------------------------------------------------------------------------------
# YOZORA - mid-engine wedge: knife nose, cab-forward glasshouse, side intakes ahead of the
# rear wheels, louvred engine lid. The top car.
# --------------------------------------------------------------------------------------
SPECS["yozora"] = dict(
    paint="#e8e8ec",
    wb=2.62, of=1.0, orr=0.92,
    wheel_r=0.325, tire_w=0.255, rim_r=0.2413, track_half=0.81, disc_r=0.18,
    arch_r=0.352, arch_lift=0.008, flare=[0.014, 0.05], flare_w=0.17,
    width=[(-2.31, 0.80), (-2.0, 0.885), (-1.31, 0.925), (-0.4, 0.912), (0.5, 0.935), (1.31, 0.955),
           (1.9, 0.94), (2.23, 0.90)],
    nose_len=0.56, nose_p=2.5, tail_len=0.22, tail_p=3.8,
    bot=[(-2.31, 0.15), (-2.0, 0.135), (-1.3, 0.125), (1.3, 0.125), (1.9, 0.17), (2.23, 0.22)],
    shoulder=[(-2.31, 0.52), (-2.05, 0.588), (-1.7, 0.668), (-1.31, 0.73), (-0.9, 0.752), (-0.4, 0.772),
              (0.4, 0.79), (1.0, 0.812), (1.6, 0.83), (2.23, 0.83)],
    crown=[(-2.33, 0.0), (-2.15, -0.012), (-1.7, -0.036), (-1.3, -0.03), (-1.12, 0.0), (1.2, 0.0), (1.5, 0.01),
           (2.23, 0.0)],
    side_sec=[(0.10, -0.045), (0.17, -0.028), (0.25, -0.012), (0.33, -0.004), (0.42, 0.0), (0.52, 0.0),
              (0.6, -0.005), (0.65, -0.012), (0.69, -0.022), (0.75, -0.036), (0.9, -0.055)],
    front_sec=[(0.13, -0.02), (0.19, 0.0), (0.25, 0.004), (0.31, -0.006), (0.37, -0.03), (0.43, -0.062),
               (0.52, -0.11)],
    rear_sec=[(0.2, -0.045), (0.3, -0.01), (0.42, 0.0), (0.6, 0.0), (0.7, -0.008), (0.8, -0.02),
              (0.92, -0.036)],
    fillet=0.045, round_b=0.028,
    blend_f=(0.3, 0.45), blend_r=(0.2, 0.3),
    rows_side=[0.22, 0.3, 0.39, 0.47, 0.54, 0.6, 0.645],
    rows_front=[0.19, 0.23, 0.27, 0.305, 0.33, 0.355, 0.375],
    rows_front_slope=[0, 0, 0, 0, 0.02, 0.02, 0.015],
    rows_rear=[0.29, 0.36, 0.44, 0.52, 0.6, 0.67, 0.73],
    hood_x=0.62, y_cowl=-1.08, door_y=[-0.92, 0.36], trunk_y=1.30, trunk_x=0.64,
    handle_z=0.66, fuel_z=0.72, fuel_dy=0.62,
    deck_vents=[(0.08, 0.52, 1.42, 1.95, 8)],
    regions=dict(
        hl=(0.36, 0.17), hl_rows=(12, 15), hl_proj=(0.3, 0.62),
        grille=(0.28,), grille_rows=(8, 10), grille_depth=0.05,
        tl=(0.26, 0.1), tl_rows=(11, 14), tl_bars=(0.5,), rev_w=0.06,
        garnish=(0.26,), garnish_rows=(11, 14), garnish_mat=None,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.42, 0.6), exh_rows=(1, 6),
        side_int=[(0.4, 0.86, 7, 11)],
    ),
    kit=_kit_from("shiden", [dict(),
                             dict(vents=[(0.14, 0.46, -1.9, -1.55, 6)]),
                             dict(bulge=0.02, scoop=(0.36, 0.05, 0.45))]),
    spoiler=_spoilers(2.23, w=0.66, span=1.44, chord=0.22, mount=0.48),
    cabin=dict(
        y_wb=-0.96, wb_len=0.22, wb_p=2.2, base_w=[(-1.0, 0.70), (-0.4, 0.77), (0.6, 0.79), (1.3, 0.74)],
        y_rb=1.28, rb_len=0.22, rb_p=2.6,
        y_wt=-0.12, wt_len=0.16, wt_p=2.2, roof_w=[(-0.1, 0.56), (0.25, 0.6), (0.6, 0.58)],
        y_rt=0.62, rt_len=0.2, rt_p=2.4,
        roof=[(-0.12, 1.08), (0.1, 1.108), (0.4, 1.112), (0.64, 1.09)], roof_crown=0.02,
        fA=0.07, fB=0.56, fC=0.74, rear_c=0.14, bulge=0.016, ws_bulge=0.028, seat_dy=0.96, rear_seat=False,
        seat_h=0.78,
    ),
)


# ======================================================================================
# Real-car-inspired silhouettes (no badges, logos, brand text or emblems). Same band/shell
# system; the newer spec keys used here (all optional, ignored by the cars above):
#   nf             front/rear band column count (finer grille and lamp shapes)
#   grille_shape / hl_shape / tl_shape / rev_shape: lists of (row0, row1, s0, s1) band regions,
#                  s = pf (front) or pr (rear) arc distance, ("c", d) = outline corner + d
#   grille_bars    "v" | "h" | "mesh" bars inside a shaped grille
#   round_lamps    round lamps on the surface: dict(key="pf"|"pr", pf, row, r, tilt, yaw, x, dz, ring, mat)
#   lamp_lines     tube graphics inside lamp recesses: dict(key, pts=[(s, row)...], mat, r, inset)
#   domes          raised hood panels added to the top surface: dict(h, w0, w1, y0, y1, ramp)
#   arch_sides     polygonal wheel arches (flat top edge)
# ======================================================================================
def _bf(centre=None, side=None, centre_rows=(5, 8), side_rows=(5, 8)):
    """Front bumper levels 0..3 from a stock centre intake (pf end) and a side intake (p0, p1)."""
    def ints(dc, ds, r0):
        out = []
        if centre:
            out.append((0.0, centre + dc, min(centre_rows[0], r0), centre_rows[1]))
        if side:
            out.append((side[0] - ds, side[1] + ds, min(side_rows[0], r0), side_rows[1]))
        return out
    return [dict(fwd=0.0, down=0.0, intakes=ints(0, 0, 5), slats=True),
            dict(fwd=0.022, down=0.02, intakes=ints(0.02, 0.01, 5), slats=True, splitter=0.03),
            dict(fwd=0.034, down=0.03, intakes=ints(0.04, 0.02, 5), slats=True, splitter=0.05,
                 canards=1, canard_rows=(7.0, 7.0)),
            dict(fwd=0.05, down=0.044, intakes=ints(0.06, 0.03, 4), slats=True, splitter=0.075,
                 ends=True, canards=2, canard_rows=(6.4, 7.8))]


def _kit(bf, hood, src="shiden"):
    k = _copy.deepcopy(SPECS[src]["kit"])
    k["bf"] = bf
    k["hood"] = hood
    return k


def _roof_spoilers(y_tail, w=0.6, span=1.4, chord=0.22, mount=0.46):
    sp = _spoilers(y_tail, span=span, chord=chord, mount=mount)
    sp["lip"] = dict(roof=True, w=w - 0.04, len=0.12, h=0.028, kick=0.05)
    sp["duck"] = dict(roof=True, w=w, len=0.2, h=0.05, kick=0.13, plates=True)
    return sp


SEC_SEDAN = dict(
    side_sec=[(0.10, -0.045), (0.18, -0.028), (0.27, -0.012), (0.36, -0.004), (0.46, 0.0), (0.62, 0.0),
              (0.72, -0.004), (0.77, -0.008), (0.8, -0.016), (0.88, -0.03), (1.0, -0.05)],
    front_sec=[(0.15, -0.02), (0.21, 0.0), (0.3, 0.006), (0.42, 0.0), (0.52, -0.016), (0.6, -0.04),
               (0.7, -0.08)],
    rear_sec=[(0.2, -0.045), (0.3, -0.01), (0.42, 0.0), (0.6, 0.0), (0.72, -0.006), (0.86, -0.02),
              (1.0, -0.036)],
)


# --------------------------------------------------------------------------------------
# M3E46 - classic 2000s two-door coupe: power-dome bonnet, twin kidney grille shapes, twin round
# projectors under one lens, fender gills, L-shaped tail lamps
# --------------------------------------------------------------------------------------
SPECS["m3e46"] = dict(
    paint="#2d5e9e", nf=28,

    wb=2.73, of=0.82, orr=0.94,
    wheel_r=0.320, tire_w=0.235, rim_r=0.2286, track_half=0.755, disc_r=0.165,
    arch_r=0.352, arch_lift=0.012, flare=[0.024, 0.032], flare_w=0.22,
    width=[(-2.185, 0.76), (-1.92, 0.848), (-1.365, 0.862), (0.0, 0.856), (1.365, 0.862), (2.0, 0.85),
           (2.305, 0.80)],
    nose_len=0.40, nose_p=3.0, tail_len=0.30, tail_p=3.4,
    bot=[(-2.185, 0.20), (-1.9, 0.17), (-1.3, 0.16), (1.3, 0.16), (1.9, 0.2), (2.305, 0.27)],
    shoulder=[(-2.185, 0.68), (-2.0, 0.70), (-1.6, 0.765), (-1.1, 0.83), (-0.6, 0.875), (0.3, 0.90),
              (1.2, 0.935), (1.8, 0.96), (2.305, 0.955)],
    crown=[(-2.2, 0.0), (-2.0, 0.02), (-1.3, 0.03), (-0.75, 0.02), (-0.55, 0.0), (1.65, 0.0), (1.9, 0.015),
           (2.305, 0.0)],
    domes=[dict(h=0.026, w0=0.16, w1=0.30, y0=-1.75, y1=-0.72, ramp=0.3)],
    **SEC_SEDAN,
    fillet=0.045, round_b=0.03,
    blend_f=(0.24, 0.36), blend_r=(0.2, 0.3),
    rows_side=[0.25, 0.34, 0.44, 0.53, 0.62, 0.70, 0.76],
    rows_front=[0.23, 0.29, 0.36, 0.42, 0.46, 0.50, 0.535],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.03, 0.02],
    rows_rear=[0.32, 0.39, 0.47, 0.56, 0.64, 0.71, 0.78],
    hood_x=0.6, y_cowl=-0.62, door_y=[-0.5, 0.78], trunk_y=1.80, trunk_x=0.6,
    handle_z=0.82, fuel_z=0.82, fuel_dy=0.4,
    regions=dict(
        hl=(0.30, 0.14), hl_rows=(10, 15), hl_proj=(0.3, 0.66),
        grille_shape=[(10, 14, 0.035, 0.21)], grille_bars="v", grille_depth=0.05, grille_slat_mat="Chrome", grille_frame="Chrome",
        tl_shape=[(12, 15, 0.30, ("c", 0.24)), (10, 12, ("c", -0.06), ("c", 0.24))],
        rev_shape=[(12, 15, 0.30, 0.40)], tl_bars=(0.6,),

        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
        side_int=[(-0.95, -0.78, 9, 11)],

    ),
    kit=_kit(_bf(centre=0.30, side=(0.44, 0.64)),
             [dict(), dict(vents=[(0.16, 0.42, -1.5, -1.15, 6)]), dict(bulge=0.03, scoop=(0.4, 0.07, 0.55))]),
    spoiler=_spoilers(2.305, w=0.64, span=1.36),
    cabin=dict(
        y_wb=-0.60, wb_len=0.22, wb_p=2.2, base_w=[(-0.65, 0.70), (0.0, 0.75), (0.9, 0.755), (1.75, 0.70)],
        y_rb=1.78, rb_len=0.30, rb_p=2.6,
        y_wt=0.20, wt_len=0.16, wt_p=2.2, roof_w=[(0.2, 0.58), (0.6, 0.615), (1.05, 0.6)],
        y_rt=1.02, rt_len=0.2, rt_p=2.4,
        roof=[(0.2, 1.335), (0.45, 1.367), (0.75, 1.372), (1.02, 1.35)], roof_crown=0.022,
        fA=0.07, fB=0.46, fC=0.80, rear_c=0.10, bulge=0.018, ws_bulge=0.03, seat_dy=0.95, b_w=0.012,
    ),
)


# --------------------------------------------------------------------------------------
# GIULIA - Italian sports saloon: triangular centre grille shape with low side intakes, short
# overhangs, high tail, slim swept lamps
# --------------------------------------------------------------------------------------
SPECS["giulia"] = dict(
    paint="#a3141c", nf=28,
    wb=2.82, of=0.82, orr=1.0,
    wheel_r=0.330, tire_w=0.255, rim_r=0.2413, track_half=0.78, disc_r=0.18,
    arch_r=0.362, arch_lift=0.012, flare=[0.022, 0.036], flare_w=0.22,
    width=[(-2.23, 0.78), (-1.95, 0.89), (-1.41, 0.905), (0.0, 0.895), (1.41, 0.905), (2.05, 0.885),
           (2.41, 0.84)],
    nose_len=0.44, nose_p=2.6, tail_len=0.30, tail_p=3.2,
    bot=[(-2.23, 0.19), (-1.9, 0.165), (-1.3, 0.155), (1.3, 0.155), (1.9, 0.2), (2.41, 0.27)],
    shoulder=[(-2.23, 0.68), (-2.05, 0.70), (-1.7, 0.765), (-1.2, 0.845), (-0.7, 0.895), (0.3, 0.93),
              (1.3, 0.965), (1.95, 0.99), (2.41, 0.985)],
    crown=[(-2.25, 0.0), (-2.05, 0.025), (-1.4, 0.04), (-0.85, 0.03), (-0.6, 0.0), (1.8, 0.0), (2.05, 0.018),
           (2.41, 0.0)],
    **SEC_SEDAN,
    fillet=0.045, round_b=0.03,
    blend_f=(0.26, 0.38), blend_r=(0.2, 0.3),
    rows_side=[0.25, 0.34, 0.44, 0.53, 0.62, 0.71, 0.78],
    rows_front=[0.22, 0.28, 0.35, 0.42, 0.47, 0.51, 0.55],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.03, 0.02],
    rows_rear=[0.33, 0.40, 0.48, 0.57, 0.65, 0.73, 0.80],
    hood_x=0.6, y_cowl=-0.66, door_y=[-0.56, 0.36, 1.14], trunk_y=1.94, trunk_x=0.6,
    handle_z=0.85, fuel_z=0.86, fuel_dy=0.36,
    regions=dict(
        hl=(0.33, 0.12), hl_rows=(12, 16), hl_proj=(0.3, 0.55, 0.78),
        grille_shape=[(12, 15, 0.0, 0.165), (11, 12, 0.0, 0.14), (10, 11, 0.0, 0.11), (9, 10, 0.0, 0.08),
                      (8, 9, 0.0, 0.05), (7, 8, 0.0, 0.025)],


        grille_bars="h", grille_depth=0.06, grille_frame="Chrome",
        tl=(0.36, 0.2), tl_rows=(11, 15), tl_bars=(0.5,), rev_w=0.07,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=_kit(_bf(side=(0.12, 0.62)),
             [dict(vents=[(0.22, 0.42, -1.78, -1.55, 4)]), dict(vents=[(0.18, 0.46, -1.8, -1.35, 7)]),
              dict(bulge=0.03, scoop=(0.4, 0.07, 0.55))]),
    spoiler=_spoilers(2.41, w=0.64, span=1.4),
    cabin=dict(
        y_wb=-0.66, wb_len=0.22, wb_p=2.2, base_w=[(-0.7, 0.72), (0.0, 0.77), (1.0, 0.78), (1.9, 0.72)]
,
        y_rb=1.92, rb_len=0.32, rb_p=2.4,
        y_wt=0.15, wt_len=0.16, wt_p=2.2, roof_w=[(0.15, 0.6), (0.6, 0.645), (1.15, 0.62)],
        y_rt=1.06, rt_len=0.2, rt_p=2.4,
        roof=[(0.15, 1.39), (0.4, 1.425), (0.7, 1.43), (1.06, 1.39)], roof_crown=0.022,
        fA=0.07, fB=0.37, fC=0.80, rear_c=0.12, bulge=0.018, ws_bulge=0.03, seat_dy=0.9, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# RS3 - five-door hot hatch: big single-frame grille shape (no emblem), wide flared arches,
# angular lamps, roof spoiler
# --------------------------------------------------------------------------------------
SPECS["rs3"] = dict(
    paint="#3d6b3c", nf=20,

    wb=2.63, of=0.88, orr=0.88,
    wheel_r=0.320, tire_w=0.255, rim_r=0.2413, track_half=0.78, disc_r=0.18,
    arch_r=0.355, arch_lift=0.012, flare=[0.036, 0.034], flare_w=0.2,
    width=[(-2.195, 0.78), (-1.9, 0.884), (-1.315, 0.89), (0.0, 0.88), (1.315, 0.89), (1.85, 0.875),
           (2.195, 0.83)],
    nose_len=0.42, nose_p=2.8, tail_len=0.2, tail_p=3.6,
    bot=[(-2.195, 0.18), (-1.85, 0.16), (-1.25, 0.15), (1.25, 0.15), (1.7, 0.19), (2.195, 0.25)],
    shoulder=[(-2.195, 0.72), (-2.0, 0.74), (-1.6, 0.80), (-1.15, 0.87), (-0.8, 0.93), (0.0, 0.96),
              (1.0, 0.985), (1.7, 1.0), (2.195, 0.995)],
    crown=[(-2.2, 0.0), (-2.0, 0.02), (-1.3, 0.03), (-0.95, 0.015), (-0.82, 0.0), (2.195, 0.0)],
    side_sec=SPECS["kaze"]["side_sec"], front_sec=SPECS["kaze"]["front_sec"], rear_sec=SPECS["kaze"]["rear_sec"],
    lamp_lines=[dict(key="pf", pts=[(0.49, 15.2), (0.68, 15.2), (("c", 0.17), 15.0)], mat="Chrome", r=0.006,
                     inset=0.015),
                dict(key="pf", pts=[(0.58, 15.2), (0.68, 11.0)], mat="Chrome", r=0.005, inset=0.015)],


    fillet=0.045, round_b=0.03,
    blend_f=(0.26, 0.38), blend_r=(0.2, 0.3),
    rows_side=[0.25, 0.34, 0.44, 0.53, 0.62, 0.71, 0.79],
    rows_front=[0.23, 0.29, 0.36, 0.43, 0.48, 0.53, 0.57],
    rows_front_slope=[0, 0, 0, 0, 0.0, 0.03, 0.03],
    rows_rear=[0.33, 0.40, 0.48, 0.57, 0.66, 0.74, 0.82],
    hood_x=0.6, y_cowl=-0.86, door_y=[-0.72, 0.30, 1.02],
    handle_z=0.86, fuel_z=0.86, fuel_dy=0.36,
    regions=dict(
        hl_shape=[(11, 16, 0.46, ("c", 0.19)), (10, 11, 0.56, ("c", 0.08))], hl_proj=(0.3, 0.55, 0.8),
        hl_back="Trim", hl_depth=0.05,

        grille_shape=[(13, 15, 0.0, 0.30), (9, 13, 0.0, 0.38), (6, 9, 0.0, 0.30)],
        grille_bars="h", grille_depth=0.06,
        tl_shape=[(12, 15, 0.30, ("c", 0.18)), (11, 12, 0.42, ("c", 0.10))], rev_shape=[(12, 15, 0.30, 0.40)],
        tl_bars=(0.5,),
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.42, 0.58), exh_rows=(1, 6),
    ),
    kit=_kit(_bf(side=(0.46, 0.68)),
             [dict(), dict(vents=[(0.14, 0.40, -1.7, -1.35, 5)]), dict(bulge=0.028, scoop=(0.34, 0.065, 0.5))]),
    spoiler=_roof_spoilers(2.195, w=0.6, span=1.36),
    cabin=dict(
        y_wb=-0.86, wb_len=0.2, wb_p=2.2, base_w=[(-0.9, 0.72), (-0.2, 0.77), (1.0, 0.78), (1.85, 0.74)],
        y_rb=1.98, rb_len=0.16, rb_p=3.0,
        y_wt=0.0, wt_len=0.16, wt_p=2.2, roof_w=[(0.0, 0.6), (0.8, 0.64), (1.5, 0.6)],
        y_rt=1.40, rt_len=0.2, rt_p=2.6,
        roof=[(0.0, 1.39), (0.35, 1.428), (0.9, 1.42), (1.4, 1.36)], roof_crown=0.02,

        fA=0.07, fB=0.38, fC=0.74, rear_c=0.16,
 bulge=0.016, ws_bulge=0.028, seat_dy=0.9, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# RS6 - long, low, wide performance estate: big single-frame grille shape, flared arches,
# long roof to a steep tailgate, lamps joined by a black strip
# --------------------------------------------------------------------------------------
SPECS["rs6"] = dict(
    paint="#868a8d", nf=20,

    wb=2.93, of=0.96, orr=1.10,
    wheel_r=0.365, tire_w=0.285, rim_r=0.2794, track_half=0.83, disc_r=0.21,
    arch_r=0.395, arch_lift=0.012, flare=[0.048, 0.05], flare_w=0.28,
    width=[(-2.425, 0.82), (-2.1, 0.925), (-1.465, 0.93), (0.0, 0.915), (1.465, 0.93), (2.15, 0.91),
           (2.565, 0.86)],
    nose_len=0.45, nose_p=2.8, tail_len=0.2, tail_p=3.8,
    bot=[(-2.425, 0.18), (-2.05, 0.16), (-1.4, 0.15), (1.4, 0.15), (2.0, 0.19), (2.565, 0.25)],
    shoulder=[(-2.425, 0.72), (-2.25, 0.75), (-1.85, 0.81), (-1.3, 0.89), (-0.9, 0.945), (0.0, 0.975),
              (1.2, 0.99), (2.0, 1.0), (2.565, 0.995)],
    crown=[(-2.45, 0.0), (-2.25, 0.02), (-1.5, 0.034), (-1.05, 0.016), (-0.92, 0.0), (2.565, 0.0)],
    side_sec=SPECS["kaze"]["side_sec"], front_sec=SPECS["kaze"]["front_sec"], rear_sec=SPECS["kaze"]["rear_sec"],
    lamp_lines=[dict(key="pf", pts=[(0.47, 15.2), (0.7, 15.2), (("c", 0.15), 15.0)], mat="Chrome", r=0.006,
                     inset=0.015),
                dict(key="pf", pts=[(0.56, 15.2), (0.68, 11.0)], mat="Chrome", r=0.005, inset=0.015)],


    fillet=0.045, round_b=0.03,
    blend_f=(0.26, 0.38), blend_r=(0.2, 0.3),
    rows_side=[0.26, 0.36, 0.46, 0.55, 0.64, 0.73, 0.80],
    rows_front=[0.23, 0.29, 0.36, 0.43, 0.48, 0.53, 0.575],
    rows_front_slope=[0, 0, 0, 0, 0.0, 0.03, 0.03],
    rows_rear=[0.33, 0.41, 0.49, 0.58, 0.67, 0.75, 0.83],
    hood_x=0.62, y_cowl=-0.95, door_y=[-0.82, 0.32, 1.18],
    handle_z=0.87, fuel_z=0.88, fuel_dy=0.36,
    regions=dict(
        hl_shape=[(11, 16, 0.44, ("c", 0.17)), (10, 11, 0.54, ("c", 0.08))], hl_proj=(0.3, 0.55, 0.8),
        hl_back="Trim", hl_depth=0.05,


        grille_shape=[(13, 15, 0.0, 0.32), (8, 13, 0.0, 0.40), (6, 8, 0.0, 0.32)],
        grille_bars="h", grille_depth=0.06,
        tl_shape=[(12, 15, 0.40, ("c", 0.18))], rev_shape=[(12, 15, 0.40, 0.50)], tl_bars=(0.5,),
        garnish=(0.40,), garnish_rows=(13, 14), garnish_mat=None,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=_kit(_bf(side=(0.50, 0.72)),

             [dict(), dict(vents=[(0.16, 0.44, -1.85, -1.45, 6)]), dict(bulge=0.03, scoop=(0.38, 0.07, 0.55))]),
    spoiler=_roof_spoilers(2.565, w=0.62, span=1.44),
    cabin=dict(
        y_wb=-0.95, wb_len=0.2, wb_p=2.2, base_w=[(-1.0, 0.73), (-0.3, 0.79), (1.2, 0.80), (2.25, 0.76)],
        y_rb=2.36, rb_len=0.16, rb_p=3.0,
        y_wt=-0.10, wt_len=0.16, wt_p=2.2, roof_w=[(-0.1, 0.6), (0.8, 0.65), (1.9, 0.6)],
        y_rt=2.12, rt_len=0.18, rt_p=2.6,
        roof=[(-0.1, 1.42), (0.4, 1.458), (1.4, 1.455), (2.12, 1.40)], roof_crown=0.02,
        fA=0.07, fB=0.33, fC=0.86, rear_c=0.07, bulge=0.016, ws_bulge=0.028, seat_dy=0.9, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# M5 - big four-door sports saloon: twin kidney grille shapes, long bonnet, Hofmeister-style C pillar
# --------------------------------------------------------------------------------------
SPECS["m5"] = dict(
    paint="#1d2430", nf=28,
    wb=2.98, of=0.87, orr=1.11,
    wheel_r=0.350, tire_w=0.275, rim_r=0.254, track_half=0.80, disc_r=0.2,
    arch_r=0.382, arch_lift=0.012, flare=[0.028, 0.032], flare_w=0.22,
    width=[(-2.36, 0.80), (-2.05, 0.912), (-1.49, 0.92), (0.0, 0.91), (1.49, 0.92), (2.15, 0.905),
           (2.6, 0.86)],
    nose_len=0.42, nose_p=3.0, tail_len=0.32, tail_p=3.4,
    bot=[(-2.36, 0.19), (-2.0, 0.165), (-1.4, 0.155), (1.4, 0.155), (2.0, 0.2), (2.6, 0.27)],
    shoulder=[(-2.36, 0.73), (-2.15, 0.755), (-1.75, 0.815), (-1.25, 0.89), (-0.8, 0.95), (0.2, 0.985),
              (1.3, 1.01), (2.05, 1.035), (2.6, 1.03)],
    crown=[(-2.38, 0.0), (-2.15, 0.025), (-1.5, 0.04), (-0.95, 0.025), (-0.72, 0.0), (1.9, 0.0), (2.15, 0.015),
           (2.6, 0.0)],
    domes=[dict(h=0.014, w0=0.2, w1=0.34, y0=-1.9, y1=-0.8, ramp=0.3)],
    **SEC_SEDAN,
    fillet=0.045, round_b=0.03,
    blend_f=(0.24, 0.36), blend_r=(0.2, 0.3),
    rows_side=[0.26, 0.36, 0.46, 0.55, 0.65, 0.74, 0.81],
    rows_front=[0.23, 0.29, 0.36, 0.43, 0.48, 0.53, 0.57],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.03, 0.02],
    rows_rear=[0.33, 0.41, 0.50, 0.59, 0.68, 0.76, 0.84],
    hood_x=0.62, y_cowl=-0.72, door_y=[-0.62, 0.44, 1.26], trunk_y=2.06, trunk_x=0.62,
    handle_z=0.88, fuel_z=0.9, fuel_dy=0.36,
    regions=dict(
        hl=(0.33, 0.15), hl_rows=(11, 15), hl_proj=(0.3, 0.64),
        grille_shape=[(9, 15, 0.03, 0.30)], grille_bars="v", grille_depth=0.06, grille_slat_mat="Chrome",
        grille_frame="Chrome",
        tl_shape=[(12, 15, 0.36, ("c", 0.26)), (10, 12, ("c", -0.08), ("c", 0.26))],
        rev_shape=[(12, 15, 0.36, 0.46)], tl_bars=(0.6,),

        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 6),
    ),
    kit=_kit(_bf(centre=0.30, side=(0.44, 0.66)),
             [dict(), dict(vents=[(0.18, 0.46, -1.85, -1.45, 6)]), dict(bulge=0.03, scoop=(0.4, 0.07, 0.55))]),
    spoiler=_spoilers(2.6, w=0.66, span=1.42),
    cabin=dict(
        y_wb=-0.72, wb_len=0.22, wb_p=2.2, base_w=[(-0.75, 0.74), (0.0, 0.79), (1.1, 0.80), (2.0, 0.74)]
,
        y_rb=2.04, rb_len=0.32, rb_p=2.4,
        y_wt=0.18, wt_len=0.16, wt_p=2.2, roof_w=[(0.2, 0.62), (0.7, 0.66), (1.3, 0.64)],
        y_rt=1.16, rt_len=0.22, rt_p=2.4,
        roof=[(0.18, 1.425), (0.5, 1.465), (0.85, 1.469), (1.16, 1.42)], roof_crown=0.022,
        fA=0.07, fB=0.37, fC=0.80, rear_c=0.12, bulge=0.018, ws_bulge=0.03, seat_dy=0.92, b_w=0.03,
    ),
)


# --------------------------------------------------------------------------------------
# GRANTURISMO - long-bonnet 2+2 grand tourer: low oval grille shape with vertical bars,
# fenders standing above the bonnet, fender vent, wide rear hips
# --------------------------------------------------------------------------------------
SPECS["granturismo"] = dict(
    paint="#1b2a4a", nf=20,
    wb=2.93, of=0.92, orr=1.12,
    wheel_r=0.345, tire_w=0.265, rim_r=0.254, track_half=0.815, disc_r=0.19,
    arch_r=0.375, arch_lift=0.01, flare=[0.026, 0.06], flare_w=0.26,
    width=[(-2.385, 0.80), (-2.05, 0.915), (-1.465, 0.93), (-0.4, 0.90), (0.6, 0.905), (1.465, 0.925),
           (2.15, 0.905), (2.585, 0.85)],
    nose_len=0.56, nose_p=2.4, tail_len=0.36, tail_p=2.9,
    bot=[(-2.385, 0.17), (-2.0, 0.15), (-1.4, 0.14), (1.4, 0.14), (2.0, 0.19), (2.585, 0.25)],
    shoulder=[(-2.385, 0.62), (-2.2, 0.65), (-1.85, 0.715), (-1.4, 0.775), (-0.8, 0.82), (-0.3, 0.84),
              (0.5, 0.855), (1.4, 0.885), (2.0, 0.90), (2.585, 0.885)],
    crown=[(-2.4, 0.0), (-2.2, 0.01), (-1.7, -0.012), (-0.9, -0.012), (-0.4, 0.0), (1.9, 0.0), (2.2, 0.016),
           (2.585, 0.0)],
    side_sec=SPECS["tsurugi"]["side_sec"], front_sec=SPECS["tsurugi"]["front_sec"],
    rear_sec=SPECS["tsurugi"]["rear_sec"],
    fillet=0.05, round_b=0.03,
    rows_side=[0.235, 0.32, 0.42, 0.5, 0.58, 0.645, 0.70],
    rows_front=[0.21, 0.26, 0.32, 0.38, 0.42, 0.46, 0.49],
    rows_front_slope=[0, 0, 0, 0, 0.05, 0.045, 0.03],
    rows_rear=[0.30, 0.37, 0.45, 0.53, 0.61, 0.68, 0.74],
    hood_x=0.64, y_cowl=-0.44, door_y=[-0.3, 0.92], trunk_y=2.16, trunk_x=0.62,
    handle_z=0.76, fuel_z=0.78, fuel_dy=0.5,
    regions=dict(
        hl_shape=[(13, 16, 0.42, ("c", 0.10)), (11, 13, 0.52, ("c", 0.06))], hl_proj=(0.4, 0.7),
        grille_shape=[(11, 12, 0.0, 0.16), (10, 11, 0.0, 0.26), (7, 10, 0.0, 0.30), (6, 7, 0.0, 0.26),
                      (5, 6, 0.0, 0.16)],

        grille_bars="v", grille_depth=0.07, grille_slat_mat="Chrome", grille_frame="Chrome",
        tl_shape=[(13, 15, 0.50, ("c", 0.10)), (9, 13, 0.62, ("c", 0.10))], rev_shape=[(9, 11, 0.62, ("c", 0.1))],
        tl_bars=(),

        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.46, 0.64), exh_rows=(1, 6),
        side_int=[(-1.02, -0.86, 8, 12)],
    ),
    kit=_kit(_bf(side=(0.40, 0.62)),
             [dict(), dict(vents=[(0.18, 0.46, -1.6, -1.15, 7)]), dict(bulge=0.034, scoop=(0.4, 0.07, 0.55))],
             src="raijin"),
    spoiler=_spoilers(2.585, w=0.66, span=1.42, chord=0.22, mount=0.46),
    cabin=dict(
        y_wb=-0.46, wb_len=0.22, wb_p=2.2, base_w=[(-0.5, 0.72), (0.1, 0.77), (1.0, 0.78), (2.05, 0.70)]
,
        y_rb=2.10, rb_len=0.42, rb_p=2.2,
        y_wt=0.38, wt_len=0.16, wt_p=2.2, roof_w=[(0.38, 0.57), (0.7, 0.61), (1.15, 0.59)],
        y_rt=1.10, rt_len=0.24, rt_p=2.2,
        roof=[(0.38, 1.315), (0.6, 1.35), (0.85, 1.353), (1.1, 1.31)], roof_crown=0.022,
        fA=0.07, fB=0.42, fC=0.76, rear_c=0.12, bulge=0.018, ws_bulge=0.03, seat_dy=0.96, b_w=0.012,
    ),
)


# --------------------------------------------------------------------------------------
# P911 - rear-engine coupe: round headlights on the front fenders, low frunk nose between them,
# sloping roof into a louvred engine lid, wide rear hips with intakes, full-width light bar
# --------------------------------------------------------------------------------------
SPECS["p911"] = dict(
    paint="#c9c9c4", nf=20,
    wb=2.45, of=1.0, orr=1.09,
    wheel_r=0.350, tire_w=0.275, rim_r=0.254, track_half=0.80, disc_r=0.2,
    arch_r=0.38, arch_lift=0.01, flare=[0.03, 0.085], flare_w=0.42,
    width=[(-2.225, 0.74), (-1.95, 0.87), (-1.225, 0.885), (-0.4, 0.86), (0.5, 0.865), (1.225, 0.885),
           (1.85, 0.87), (2.315, 0.83)],
    nose_len=0.62, nose_p=2.2, tail_len=0.42, tail_p=2.3,
    bot=[(-2.225, 0.17), (-1.9, 0.15), (-1.2, 0.14), (1.2, 0.14), (1.8, 0.18), (2.315, 0.25)],
    shoulder=[(-2.225, 0.57), (-2.05, 0.62), (-1.7, 0.72), (-1.25, 0.80), (-0.8, 0.83), (-0.3, 0.845),
              (0.4, 0.87), (1.0, 0.93), (1.4, 0.97), (1.8, 0.975), (2.1, 0.96), (2.315, 0.93)],
    crown=[(-2.24, 0.0), (-2.05, -0.015), (-1.6, -0.07), (-1.0, -0.065), (-0.75, -0.03), (-0.6, 0.0), (1.3, 0.0),
           (1.65, 0.035), (2.0, 0.03), (2.315, 0.0)],
    side_sec=SPECS["yozora"]["side_sec"], front_sec=SPECS["hibana"]["front_sec"],
    rear_sec=[(0.2, -0.05), (0.3, -0.012), (0.42, 0.0), (0.55, 0.0), (0.65, -0.015), (0.75, -0.04),
              (0.85, -0.08), (0.97, -0.14)],

    fillet=0.05, round_b=0.03,
    blend_f=(0.32, 0.45), blend_r=(0.3, 0.4),
    rows_side=[0.24, 0.33, 0.42, 0.5, 0.58, 0.65, 0.71],
    rows_front=[0.20, 0.25, 0.30, 0.35, 0.38, 0.41, 0.44],
    rows_front_slope=[0, 0, 0, 0, 0.03, 0.04, 0.05],
    rows_rear=[0.31, 0.39, 0.47, 0.55, 0.63, 0.70, 0.77],
    hood_x=0.5, y_cowl=-0.62, door_y=[-0.48, 0.62], trunk_y=1.70, trunk_x=0.55,
    handle_z=0.74, fuel_z=0.78, fuel_dy=1.5,
    deck_vents=[(0.0, 0.40, 1.78, 2.10, 8)],
    round_lamps=[dict(pf=("c", -0.06), row=14.0, r=0.095, tilt=28, ring=True, dz=0.01)],
    regions=dict(
        hl_shape=[], hl_proj=(),
        grille_shape=[],
        tl_shape=[(13, 15, 0.0, ("c", 0.10))], rev_shape=[], tl_bars=(), tl_depth=0.03,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.42, 0.6), exh_rows=(1, 6),
        side_int=[(0.58, 0.86, 9, 13)],
    ),
    kit=_kit(_bf(centre=0.26, side=(0.38, 0.62)),
             [dict(), dict(vents=[(0.1, 0.34, -1.7, -1.4, 5)]), dict(bulge=0.02, scoop=(0.32, 0.05, 0.45))]),
    spoiler=_spoilers(2.315, w=0.64, span=1.36, chord=0.22, mount=0.44),
    cabin=dict(
        y_wb=-0.64, wb_len=0.22, wb_p=2.2, base_w=[(-0.65, 0.70), (0.0, 0.745), (0.8, 0.74), (1.6, 0.60)]
,
        y_rb=1.64, rb_len=0.44, rb_p=2.0,
        y_wt=0.08, wt_len=0.16, wt_p=2.2, roof_w=[(0.08, 0.56), (0.45, 0.58), (0.9, 0.52)],
        y_rt=0.84, rt_len=0.26, rt_p=2.0,
        roof=[(0.08, 1.272), (0.28, 1.30), (0.5, 1.292), (0.84, 1.22)], roof_crown=0.025,
        fA=0.07, fB=0.56, fC=0.80, rear_c=0.16, bulge=0.018, ws_bulge=0.03, seat_dy=0.92, b_w=0.015,
    ),
)


# --------------------------------------------------------------------------------------
# F8 - mid-engine berlinetta: low nose with a duct across the bonnet, swept lamps, deep side
# intakes, twin round tail lamps per side, louvred engine cover
# --------------------------------------------------------------------------------------
SPECS["f8"] = dict(
    paint="#c0101a", nf=20,
    wb=2.65, of=1.03, orr=0.93,
    wheel_r=0.340, tire_w=0.255, rim_r=0.254, track_half=0.82, disc_r=0.2,
    arch_r=0.37, arch_lift=0.008, flare=[0.02, 0.06], flare_w=0.22,
    width=[(-2.355, 0.80), (-2.0, 0.915), (-1.325, 0.94), (-0.4, 0.91), (0.5, 0.935), (1.325, 0.94),
           (1.9, 0.925), (2.255, 0.88)],
    nose_len=0.55, nose_p=2.4, tail_len=0.25, tail_p=3.6,
    bot=[(-2.355, 0.15), (-2.0, 0.135), (-1.3, 0.125), (1.3, 0.125), (1.9, 0.17), (2.255, 0.22)],
    shoulder=[(-2.355, 0.52), (-2.1, 0.60), (-1.75, 0.70), (-1.325, 0.785), (-0.9, 0.79), (-0.4, 0.78),
              (0.4, 0.80), (1.0, 0.86), (1.6, 0.915), (2.255, 0.925)],
    crown=[(-2.37, 0.0), (-2.15, -0.015), (-1.7, -0.06), (-1.3, -0.065), (-1.08, 0.0), (1.2, 0.0), (1.6, 0.02),
           (2.255, 0.0)],
    side_sec=SPECS["yozora"]["side_sec"], front_sec=SPECS["yozora"]["front_sec"],
    rear_sec=SPECS["yozora"]["rear_sec"],
    fillet=0.045, round_b=0.028,
    blend_f=(0.3, 0.45), blend_r=(0.2, 0.3),
    rows_side=[0.22, 0.3, 0.39, 0.47, 0.54, 0.6, 0.645],
    rows_front=[0.19, 0.23, 0.27, 0.305, 0.33, 0.355, 0.375],
    rows_front_slope=[0, 0, 0, 0, 0.02, 0.02, 0.015],
    rows_rear=[0.29, 0.36, 0.44, 0.52, 0.6, 0.67, 0.73],
    hood_x=0.62, y_cowl=-1.10, door_y=[-0.94, 0.30], trunk_y=1.52, trunk_x=0.64,
    handle_z=0.66, fuel_z=0.72, fuel_dy=0.62,
    deck_vents=[(0.08, 0.50, 1.62, 2.02, 7)],
    round_lamps=[dict(key="pr", pf=0.48, row=12.0, r=0.058, mat="Taillight", bezel=0.012),
                 dict(key="pr", pf=0.66, row=12.0, r=0.058, mat="Taillight", bezel=0.012, aux=True)],
    regions=dict(
        hl=(0.30, 0.16), hl_rows=(12, 16), hl_proj=(0.35, 0.65),
        grille_shape=[],
        tl_shape=[], tl_bars=(),
        garnish=(0.40,), garnish_rows=(9, 13), garnish_mat=None,
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.42, 0.6), exh_rows=(1, 6),
        side_int=[(0.42, 0.88, 7, 12)],
    ),
    kit=_kit(_bf(centre=0.32, side=(0.44, 0.68)),
             [dict(vents=[(0.02, 0.36, -1.98, -1.80, 2)]), dict(vents=[(0.02, 0.4, -1.98, -1.55, 6)]),
              dict(bulge=0.02, scoop=(0.36, 0.05, 0.45))]),
    spoiler=_spoilers(2.255, w=0.66, span=1.44, chord=0.22, mount=0.48),
    cabin=dict(
        y_wb=-1.0, wb_len=0.22, wb_p=2.2, base_w=[(-1.05, 0.70), (-0.4, 0.78), (0.5, 0.80), (1.4, 0.70)]
,
        y_rb=1.46, rb_len=0.36, rb_p=2.2,
        y_wt=-0.18, wt_len=0.16, wt_p=2.2, roof_w=[(-0.18, 0.56), (0.2, 0.6), (0.6, 0.57)],
        y_rt=0.52, rt_len=0.2, rt_p=2.4,
        roof=[(-0.18, 1.18), (0.02, 1.204), (0.25, 1.206), (0.52, 1.17)], roof_crown=0.02,
        fA=0.07, fB=0.56, fC=0.72, rear_c=0.2, bulge=0.016, ws_bulge=0.028, seat_dy=0.96, rear_seat=False,
        seat_h=0.78,
    ),
)


# --------------------------------------------------------------------------------------
# HURACAN - very sharp, low wedge: hexagonal arches, angular lamps with Y graphics, huge
# triangular side intakes, black rear mesh panel, louvred engine cover
# --------------------------------------------------------------------------------------
SPECS["huracan"] = dict(
    paint="#7fbf1f", nf=20,
    wb=2.62, of=1.03, orr=0.87,
    wheel_r=0.330, tire_w=0.245, rim_r=0.254, track_half=0.82, disc_r=0.19,
    arch_r=0.36, arch_lift=0.01, flare=[0.02, 0.04], flare_w=0.18, arch_sides=6,
    width=[(-2.34, 0.78), (-2.0, 0.90), (-1.31, 0.935), (-0.4, 0.915), (0.5, 0.93), (1.31, 0.94),
           (1.85, 0.925), (2.18, 0.89)],
    nose_len=0.6, nose_p=2.6, tail_len=0.2, tail_p=4.0,
    bot=[(-2.34, 0.14), (-2.0, 0.125), (-1.3, 0.115), (1.3, 0.115), (1.85, 0.16), (2.18, 0.2)],
    shoulder=[(-2.34, 0.47), (-2.1, 0.56), (-1.7, 0.68), (-1.31, 0.765), (-0.95, 0.775), (-0.4, 0.77),
              (0.4, 0.79), (1.0, 0.84), (1.6, 0.89), (2.18, 0.90)],
    crown=[(-2.35, 0.0), (-2.1, -0.012), (-1.7, -0.055), (-1.3, -0.055), (-1.0, 0.0), (1.2, 0.0), (1.6, 0.015),
           (2.18, 0.0)],
    side_sec=[(0.10, -0.04), (0.17, -0.024), (0.25, -0.01), (0.33, -0.002), (0.42, 0.0), (0.52, 0.0),
              (0.58, -0.004), (0.62, -0.02), (0.68, -0.04), (0.75, -0.06), (0.9, -0.09)],
    front_sec=[(0.13, -0.02), (0.19, 0.0), (0.25, 0.004), (0.31, -0.01), (0.37, -0.04), (0.43, -0.08),
               (0.52, -0.14)],
    rear_sec=[(0.2, -0.04), (0.3, -0.008), (0.42, 0.0), (0.6, 0.0), (0.7, -0.004), (0.8, -0.01),
              (0.92, -0.02)],
    fillet=0.03, round_b=0.022,
    blend_f=(0.3, 0.45), blend_r=(0.16, 0.24),
    rows_side=[0.21, 0.29, 0.38, 0.46, 0.53, 0.59, 0.635],
    rows_front=[0.18, 0.22, 0.26, 0.29, 0.315, 0.34, 0.36],
    rows_front_slope=[0, 0, 0, 0, 0.02, 0.02, 0.015],
    rows_rear=[0.28, 0.35, 0.43, 0.51, 0.59, 0.66, 0.72],
    hood_x=0.6, y_cowl=-1.0, door_y=[-0.86, 0.34], trunk_y=1.56, trunk_x=0.62,
    handle_z=0.64, fuel_z=0.72, fuel_dy=0.6,
    deck_vents=[(0.06, 0.46, 1.64, 2.0, 6)],
    lamp_lines=[dict(key="pf", pts=[(0.30, 15.0), (("c", 0.17), 15.0)], mat="Chrome", r=0.006, inset=0.02),
                dict(key="pf", pts=[(0.56, 15.0), (0.68, 11.6)], mat="Chrome", r=0.006, inset=0.02),
                dict(key="pf", pts=[(0.56, 15.0), (0.44, 11.6)], mat="Chrome", r=0.006, inset=0.02),
                dict(key="pr", pts=[(0.44, 14.3), (("c", 0.04), 14.3)], mat="Taillight", r=0.007, inset=0.012),
                dict(key="pr", pts=[(0.62, 14.3), (0.70, 12.4)], mat="Taillight", r=0.007, inset=0.012),
                dict(key="pr", pts=[(0.62, 14.3), (0.54, 12.4)], mat="Taillight", r=0.007, inset=0.012)],
    regions=dict(
        hl_shape=[(13, 16, 0.26, ("c", 0.20)), (11, 13, 0.40, ("c", 0.08))], hl_proj=(), hl_back="Trim",
        hl_depth=0.04,
        grille_shape=[],
        tl_shape=[(14, 16, 0.40, ("c", 0.06)), (12, 14, 0.50, ("c", -0.02))], rev_shape=[], tl_bars=(),
        tl_back="Trim", tl_depth=0.03,
        garnish=(0.40,), garnish_rows=(7, 12), garnish_mat=None,
        plate=(0.25,), plate_rows=(5, 7),
        exh=(0.42, 0.6), exh_rows=(1, 6),
        side_int=[(0.40, 0.92, 6, 12)],
    ),
    kit=_kit(_bf(centre=0.24, side=(0.38, 0.72)),
             [dict(), dict(vents=[(0.12, 0.44, -1.95, -1.55, 6)]), dict(bulge=0.02, scoop=(0.36, 0.05, 0.45))]),
    spoiler=_spoilers(2.18, w=0.66, span=1.44, chord=0.22, mount=0.48),
    cabin=dict(
        y_wb=-0.98, wb_len=0.24, wb_p=2.0, base_w=[(-1.0, 0.70), (-0.4, 0.78), (0.5, 0.80), (1.45, 0.70)]
,
        y_rb=1.50, rb_len=0.34, rb_p=2.2,
        y_wt=-0.16, wt_len=0.18, wt_p=1.9, roof_w=[(-0.16, 0.55), (0.2, 0.58), (0.56, 0.55)],
        y_rt=0.50, rt_len=0.2, rt_p=2.2,
        roof=[(-0.16, 1.14), (0.04, 1.165), (0.26, 1.162), (0.50, 1.12)], roof_crown=0.018,
        fA=0.07, fB=0.6, fC=0.78, rear_c=0.16, bulge=0.012, ws_bulge=0.024, seat_dy=0.96, rear_seat=False,
        seat_h=0.75,
    ),
)


# --------------------------------------------------------------------------------------
# G63 - boxy, upright off-roader: flat panels, near-vertical glass, round headlights, flat
# vertical-bar grille shape, square arches with flares, flat rear without a spare wheel
# --------------------------------------------------------------------------------------
_G_SIDE = [(0.30, -0.03), (0.40, -0.006), (0.5, 0.0), (1.08, 0.0), (1.16, -0.004), (1.22, -0.012),
           (1.32, -0.03)]
SPECS["g63"] = dict(
    paint="#202326", nf=16,
    wb=2.89, of=0.85, orr=0.96,
    wheel_r=0.390, tire_w=0.295, rim_r=0.2794, track_half=0.82, disc_r=0.21,
    arch_r=0.425, arch_lift=0.03, flare=[0.06, 0.06], flare_w=0.14,
    width=[(-2.295, 0.90), (-2.1, 0.925), (-1.445, 0.93), (0.0, 0.93), (1.445, 0.93), (2.2, 0.925),
           (2.405, 0.91)],
    nose_len=0.16, nose_p=6.0, tail_len=0.12, tail_p=6.0,
    bot=[(-2.295, 0.42), (-2.0, 0.31), (-1.4, 0.29), (1.4, 0.29), (2.0, 0.31), (2.405, 0.44)],
    shoulder=[(-2.295, 1.15), (-2.1, 1.175), (-1.5, 1.20), (-0.9, 1.22), (0.0, 1.24), (2.405, 1.25)],
    crown=[(-2.3, 0.0), (-2.1, 0.012), (-1.0, 0.015), (-0.85, 0.0), (2.405, 0.0)],
    side_sec=_G_SIDE, front_sec=_G_SIDE, rear_sec=_G_SIDE,
    fillet=0.03, round_b=0.03,
    blend_f=(0.08, 0.12), blend_r=(0.08, 0.12),
    rows_side=[0.40, 0.50, 0.60, 0.70, 0.82, 0.94, 1.04],
    rows_front=[0.49, 0.56, 0.63, 0.70, 0.82, 0.93, 1.01],
    rows_rear=[0.52, 0.60, 0.68, 0.76, 0.87, 0.97, 1.05],
    hood_x=0.72, y_cowl=-0.86, door_y=[-0.72, 0.36, 1.26],
    handle_z=1.12, fuel_z=1.1, fuel_dy=0.3,
    round_lamps=[dict(pf=0.60, row=12.0, r=0.105, ring=True, bezel=0.02, proud=0.03)],

    boxes=[dict(size=(0.09, 0.05, 0.035), loc=(0.84, -2.18, 1.19), mat="Headlight"),
           dict(size=(0.11, 0.07, 0.02), loc=(0.84, -2.18, 1.168), mat="Trim")],
    regions=dict(
        hl_shape=[], hl_proj=(),
        grille_shape=[(8, 14, 0.0, 0.34)], grille_bars="v", grille_depth=0.05, grille_slat_mat="Chrome",
        tl_shape=[(8, 13, 0.66, ("c", -0.01))], rev_shape=[(8, 9, 0.66, ("c", -0.01))], tl_bars=(),
        plate=(0.25,), plate_rows=(6, 8),
        exh=(0.44, 0.62), exh_rows=(1, 5),
    ),
    kit=_kit(_bf(centre=0.30, side=(0.46, 0.70)),
             [dict(), dict(vents=[(0.2, 0.5, -1.95, -1.55, 6)]), dict(bulge=0.03, scoop=(0.46, 0.08, 0.6))]),
    spoiler=dict(
        lip=dict(roof=True, w=0.7, len=0.12, h=0.028, kick=0.05),
        duck=dict(roof=True, w=0.74, len=0.22, h=0.05, kick=0.12, plates=True),
        wing3=dict(y=1.9, mounts=0.5, h=0.12, span=1.5, chord=0.22, aoa=6, mat="Paint", on_roof=True),
        wing4=dict(y=1.9, mounts=0.56, h=0.2, span=1.74, chord=0.28, aoa=8, mat="Trim", ep_mat="Paint",
                   ep_down=0.05, on_roof=True),
        wing5=dict(y=1.9, mounts=0.56, h=0.24, span=1.64, chord=0.26, aoa=7, gap=0.11, mat="Paint",
                   ep_mat="Trim", ep_down=0.05, on_roof=True),
    ),
    cabin=dict(
        y_wb=-0.86, wb_len=0.08, wb_p=6.0, base_w=[(-0.9, 0.85), (0.0, 0.86), (2.3, 0.85)],
        y_rb=2.36, rb_len=0.08, rb_p=6.0,
        y_wt=-0.62, wt_len=0.08, wt_p=6.0, roof_w=[(-0.6, 0.79), (1.0, 0.80), (2.3, 0.79)],
        y_rt=2.32, rt_len=0.08, rt_p=6.0,
        roof=[(-0.62, 1.95), (0.0, 1.966), (2.32, 1.966)], roof_crown=0.012,
        fA=0.05, fB=0.33, fC=0.84, rear_c=0.06, bulge=0.004, ws_bulge=0.004, seat_dy=0.95, b_w=0.03,
        seat_h=1.0,
    ),
)
