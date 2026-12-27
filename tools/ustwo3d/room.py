"""Open-front miniature room and eight catalog-addressable furniture assets."""
from __future__ import annotations
import math,random
from mathutils import Vector
import bpy
from common import MeshBatch,bevel_cube,cylinder_between,lathe,material,root
from tree import build_tree

ROOM_W=2.35;ROOM_D=1.62;ROOM_H=1.74

def build_shell(evening=False):
    asset=root("RoomShellEvening" if evening else "RoomShellDay")
    cream=material("wall_side" if evening else "wall",.92,"linen")
    back=material("wall" if evening else "cream",.9,"linen")
    wood=material("wood",.75,"wood");lightwood=material("wood_light",.7,"wood")
    pane=material("glass_night" if evening else "glass_day",.28)
    # Raised plank floor with proper thickness and a narrow front fascia.
    floor=bevel_cube("Shell_FloorSlab",(0,0,.035),(ROOM_W,ROOM_D,.13),wood,.035,asset,5)
    planks=material("wood_light" if evening else "wood",.76,"wood")
    for i in range(8):
        y=-.70+i*.195
        bevel_cube(f"Floorboard_{i+1:02}",(0,y,.106),(ROOM_W-.055,.184,.022),planks,.009,asset,3)
    # Back wall deliberately frames a deep recessed window opening, no floating pane overlay.
    y=.755;th=.13
    wx=-.36;ww=.88;zlo=.91;zhi=1.55
    left_edge=-ROOM_W/2;right_edge=ROOM_W/2
    bevel_cube("Wall_Back_LeftOfWindow",((left_edge+wx-ww/2)/2,y,.91),(wx-ww/2-left_edge,th,1.69),back,.018,asset,3)
    bevel_cube("Wall_Back_RightOfWindow",((wx+ww/2+right_edge)/2,y,.91),(right_edge-wx-ww/2,th,1.69),back,.018,asset,3)
    bevel_cube("Wall_Back_UnderWindow",(wx,y,(.105+zlo)/2),(ww,th,zlo-.105),back,.012,asset,3)
    bevel_cube("Wall_Back_AboveWindow",(wx,y,(zhi+1.755)/2),(ww,th,1.755-zhi),back,.012,asset,3)
    # Solid left return keeps the room readable while the open front remains unobstructed.
    bevel_cube("Wall_Left_Return",(-1.12,0,.91),(.12,1.53,1.69),cream,.025,asset,4)
    # Deep jambs, carved sill, and layered timber casing make the window visibly recessed.
    for x in (wx-ww/2,wx+ww/2):
        bevel_cube("Window_Recess_Jamb",(x,.66,(zlo+zhi)/2),(.055,.18,zhi-zlo+.04),lightwood,.018,asset,3)
    for z in (zlo,zhi):bevel_cube("Window_Recess_HeaderSill",(wx,.66,z),(ww+.06,.18,.055),lightwood,.018,asset,3)
    bevel_cube("Window_Sill_Ledge",(wx,.56,zlo-.018),(ww+.16,.25,.075),wood,.025,asset,4)
    # Two glazing panels and a slender mullion show daylight depth.
    bevel_cube("Window_Glass_Left",(wx-ww*.245,.674,(zlo+zhi)/2),(ww*.48,.012,zhi-zlo-.08),pane,.008,asset,2)
    bevel_cube("Window_Glass_Right",(wx+ww*.245,.674,(zlo+zhi)/2),(ww*.48,.012,zhi-zlo-.08),pane,.008,asset,2)
    bevel_cube("Window_Mullion_Vertical",(wx,.642,(zlo+zhi)/2),(.025,.045,zhi-zlo),wood,.009,asset,3)
    bevel_cube("Window_Mullion_Horizontal",(wx,.642,(zlo+zhi)/2),(ww,.045,.022),wood,.008,asset,3)
    # Continuous baseboards at floor join; wall seam caps do not float in front of the room.
    bevel_cube("Back_Wood_Baseboard",(0,.665,.19),(ROOM_W-.08,.075,.16),wood,.018,asset,3)
    bevel_cube("Left_Wood_Baseboard",(-1.035,-.02,.19),(.075,1.40,.16),wood,.018,asset,3)
    # A restrained paper twig and leaves outside the sill provide scale without competing.
    twig=MeshBatch();leaves=MeshBatch()
    twig.tube([(wx-.35,.82,.58),(wx-.23,.84,.72),(wx-.04,.83,.82),(wx+.12,.84,.72)],[.011,.009,.006,.003],7,4)
    for pos,vec in [((wx-.24,.83,.70),(-.3,0,.6)),((wx-.13,.84,.77),(.2,0,.7)),((wx+.015,.84,.78),(.2,0,.6)),((wx+.12,.84,.73),(.45,0,.3))]:leaves.leaf(pos,vec,.095,.042,.016)
    twig.object("Window_OutsidePaperTwig",wood,asset);leaves.object("Window_OutsidePaperLeaves",material("leaf_light",.8),asset)
    return asset

def build_sofa():
    asset=root("ItemSofaCream");linen=material("linen_light",.84,"linen");shade=material("linen",.89,"linen");seam=material("paper",.87)
    wood=material("wood",.72,"wood");sage=material("sage",.9,"linen")
    # Tailored two-seat silhouette: deep arms, a continuous back, two inset cushions,
    # piping, turned feet, and a stitched leaf pillow.
    bevel_cube("Sofa_UpholsteredSeatBase",(0,-.045,.245),(1.30,.67,.30),shade,.13,asset,7)
    bevel_cube("Sofa_ContinuousTuftedBack",(0,.245,.475),(1.22,.27,.57),linen,.13,asset,7)
    for s in (-1,1):
        bevel_cube("Sofa_RoundedArm",(s*.56,-.005,.355),(.23,.64,.44),linen,.105,asset,7)
        cylinder_between("Sofa_TaperedOakFoot",(s*.48,.205,.025),(s*.48,.19,.15),.035,wood,asset,18)
        cylinder_between("Sofa_TaperedOakFoot",(s*.48,-.25,.025),(s*.48,-.24,.15),.035,wood,asset,18)
    for x in (-.275,.275):
        bevel_cube("Sofa_IndividualSeatCushion",(x,-.10,.386),(.535,.455,.145),material("linen_light",.87,"linen"),.073,asset,6)
    seams=MeshBatch()
    for x in (-.275,.275):
        seams.tube([(x-.225,-.315,.386),(x-.20,-.331,.414),(x,-.334,.418),(x+.20,-.331,.414),(x+.225,-.315,.386)],[.003]*5,5,4)
    seams.object("Sofa_HandPipedCushionSeams",seam,asset)
    pillow=bevel_cube("Sofa_StitchedThrowPillow",(-.36,.055,.53),(.25,.105,.23),sage,.075,asset,6)
    motif=MeshBatch();motif.leaf((-.36,-.004,.51),(0,0,1),.105,.065,.01,lobe=True);motif.object("Sofa_PillowLeafEmbroidery",material("rose",.9),asset)
    return asset

def build_bed():
    asset=root("ItemBedLinen");wood=material("wood",.72,"wood");linen=material("linen_light",.84,"linen");cover=material("linen",.9,"linen")
    bevel_cube("Bed_SolidRoundedFrame",(0,0,.18),(1.35,.95,.27),wood,.075,asset,6)
    mattress=MeshBatch();mattress.ellipsoid((0,-.015,.36),(.66,.45,.19),16,24);mattress.object("Bed_DeepMattress",linen,asset)
    headboard=MeshBatch();headboard.ellipsoid((0,.43,.51),(.72,.075,.48),15,24);headboard.object("Bed_UpholsteredHeadboard",cover,asset)
    blanket=MeshBatch();
    # A folded, gently rumpled quilt edge reads as cloth, not a flat tile.
    blanket.ellipsoid((.07,-.23,.489),(.59,.24,.065),13,23);blanket.object("Bed_FoldedQuilt",material("rose_light",.93,"linen"),asset)
    folds=MeshBatch()
    for x in [-.38,-.18,.02,.22,.42]:folds.tube([(x,.0,.5),(x+.018,-.13,.54),(x-.012,-.29,.545),(x+.02,-.44,.51)],[.0025,.003,.0026,.0015],5,4)
    folds.object("Bed_QuiltStitching",material("rose",.88),asset)
    pillows=MeshBatch()
    for x in (-.32,.32):pillows.ellipsoid((x,.25,.52),(.25,.16,.09),12,18)
    pillows.object("Bed_LinenPillows",material("porcelain",.9,"linen"),asset)
    for x in (-.55,.55):
        for y in (-.34,.34):cylinder_between("Bed_TurnedFoot",(x,y,.02),(x*.96,y*.96,.22),.045,wood,asset,18)
    return asset

def build_table():
    asset=root("ItemTableOak");wood=material("wood_light",.64,"wood");dark=material("wood_dark",.68,"wood")
    bevel_cube("Table_OvalSolidOakTop",(0,0,.52),(1.08,.72,.105),wood,.15,asset,8)
    # Rounded cross rails and four subtly splayed legs.
    for y in (-.25,.25):bevel_cube("Table_ApronRail",(0,y,.39),(.82,.065,.18),dark,.025,asset,4)
    for s in (-1,1):
        for y in (-.25,.25):cylinder_between("Table_SplayedTurnedLeg",(s*.37,y,.055),(s*.30,y*.92,.43),.048,wood,asset,18)
    grain=MeshBatch()
    for y in (-.24,0,.24):grain.tube([(-.39,y,.578),(-.15,y+.012,.579),(.12,y-.008,.579),(.40,y,.578)],[.0015]*4,5,5)
    grain.object("Table_FineGrainInlay",material("honey",.9),asset)
    book=bevel_cube("Table_QuietlyPlacedBook",(-.25,.05,.60),(.29,.20,.055),material("rose",.82,"linen"),.025,asset,3)
    for i in range(3):cylinder_between("Table_StonewareVase",(.29,.12,.59),(.29,.12,.68+i*.025),.045-i*.004,material("porcelain",.33),asset,16)
    return asset

def build_bookshelf():
    asset=root("ItemBookshelfMini");wood=material("wood",.72,"wood");trim=material("wood_light",.67,"wood")
    # Open-backed shelf with curved uprights, three shelves and visible staggered book spines.
    bevel_cube("Bookcase_BackPanel",(0,.035,.68),(.73,.075,1.24),wood,.055,asset,5)
    for x in (-.34,.34):
        bevel_cube("Bookcase_RoundedStile",(x,0,.68),(.105,.20,1.34),trim,.045,asset,5)
        cylinder_between("Bookcase_SoftFoot",(x,0,.025),(x*.96,0,.14),.045,wood,asset,16)
    for z in (.18,.53,.88,1.23):
        bevel_cube("Bookcase_ThickShelfLip",(0,-.005,z),(.74,.24,.085),trim,.035,asset,5)
        bevel_cube("Bookcase_ShelfSurface",(0,-.025,z+.045),(.68,.24,.035),wood,.016,asset,4)
    colors=["rose","leaf_light","honey","sage","porcelain"]
    rng=random.Random(321)
    for row,z in enumerate((.30,.65,1.00)):
        x=-.27
        for j in range(5):
            width=rng.uniform(.08,.115);height=rng.uniform(.16,.24)
            b=bevel_cube(f"Book_Spines_{row}_{j}",(x+width/2,-.085,z+height/2),(width,.11,height),material(colors[(row+j)%len(colors)],.87,"linen"),.012,asset,3)
            b.rotation_euler[1]=rng.uniform(-.08,.08);x+=width+.018
            if x>.28:break
    return asset

def build_lamp():
    asset=root("ItemLampWarm");wood=material("wood",.67,"wood");linen=material("linen_light",.88,"linen");metal=material("metal",.34,metallic=.54)
    lathe("Lamp_WeightedBase",[(.15,.025),(.17,.045),(.16,.08),(.12,.105),(.07,.13)],metal,36,asset)
    cylinder_between("Lamp_TaperedStem",(0,0,.10),(0,0,.83),.026,wood,asset,20)
    # Trapezoidal linen drum has rolled top/bottom hems and vertical stitched pleats.
    shade=lathe("Lamp_LinenPleatedShade",[(.25,.72),(.095,1.15),(.09,1.18),(.235,.75),(.25,.72)],linen,40,asset)
    hems=MeshBatch()
    for z,r in [(.75,.235),(1.16,.095)]:
        hems.tube([(r*math.cos(a*math.tau/80),r*math.sin(a*math.tau/80),z) for a in range(80)],[.008]*80,6,1,False,False)
    hems.object("Lamp_RolledShadeHems",material("paper",.87),asset)
    ribs=MeshBatch()
    for i in range(24):
        a=i*math.tau/24; ribs.tube([(.23*math.cos(a),.23*math.sin(a),.76),(.16*math.cos(a),.16*math.sin(a),.94),(.095*math.cos(a),.095*math.sin(a),1.15)],[.0025,.0022,.001],5,3)
    ribs.object("Lamp_SewnShadeRibs",material("linen",.9),asset)
    glow=MeshBatch();glow.ellipsoid((0,0,.81),(.055,.055,.085),9,14)
    gmat=bpy.data.materials.new("Ustwo_LampWarmGlow");gmat.diffuse_color=(1,.65,.25,1);gmat.use_nodes=True
    bsdf=gmat.node_tree.nodes.get("Principled BSDF");bsdf.inputs["Base Color"].default_value=(1,.65,.25,1);bsdf.inputs["Emission Color"].default_value=(1,.49,.14,1);bsdf.inputs["Emission Strength"].default_value=1.7
    g=glow.object("LampGlow",gmat,asset)
    return asset

def build_rug():
    asset=root("ItemRugRose");cloth=material("rug",.96,"linen");edge=material("rose",.92)
    bevel_cube("Rug_SoftBoundedWovenOval",(0,0,.026),(1.28,.92,.045),cloth,.22,asset,8)
    # Woven inset bands, interrupted edge stitches and cotton fringe all sit on the same plane.
    bands=MeshBatch()
    for x in (-.48,-.36,.36,.48):
        bands.tube([(x,-.33,.052),(x,-.15,.053),(x,.10,.053),(x,.33,.052)],[.0023]*4,5,4)
    for y in (-.30,.30):bands.tube([(-.48,y,.052),(-.24,y+.008,.053),(0,y,.054),(.24,y-.008,.053),(.48,y,.052)],[.0022]*5,5,5)
    bands.object("Rug_QuietWovenBorder",edge,asset)
    fringe=MeshBatch()
    for end in (-1,1):
        for i in range(15):
            x=-.43+i*.061
            fringe.tube([(x,end*.39,.025),(x+.004,end*.455,.023),(x-.003,end*.50,.018)],[.005,.004,.001],5,3)
    fringe.object("Rug_HandKnottedFringe",material("linen_light",.95,"linen"),asset)
    return asset

def build_frame():
    asset=root("ItemFrameWall");wood=material("wood_light",.65,"wood");dark=material("wood_dark",.6,"wood");paper=material("paper",.94,"linen")
    w=.60;h=.47;th=.075;depth=.075
    # Mitered visible rails and an inset image well; Swift replaces only ImageOpening.
    for x in (-w/2+th/2,w/2-th/2):bevel_cube("Frame_SideRail",(x,0,h/2),(th,depth,h),wood,.025,asset,5)
    for z in (th/2,h-th/2):bevel_cube("Frame_TopBottomRail",(0,-.004,z),(w,depth,th),wood,.024,asset,5)
    bevel_cube("ImageOpening",(0,depth*.38,h/2),(w-th*1.45,.009,h-th*1.45),paper,.006,asset,2)
    bevel_cube("Frame_RecessedInnerLiner",(0,depth*.52,h/2),(w-th*1.23,.018,h-th*1.23),dark,.01,asset,3)
    # Two-lobed leaf maker's corner; the motif is carved into the timber, not floating.
    mark=MeshBatch();mark.leaf((w*.31,-depth*.58,h*.83),(0,0,1),.095,.066,.002,lobe=True);mark.object("Frame_TwoLobedLeafInlay",material("leaf",.9),asset)
    cylinder_between("Frame_HangerHook",(0,depth*.22,h),(0,depth*.22,h+.09),.018,dark,asset,12)
    return asset

def build_item(code):
    return {"sofa_cream":build_sofa,"bed_linen":build_bed,"table_oak":build_table,
      "bookshelf_mini":build_bookshelf,"lamp_warm":build_lamp,"rug_rose":build_rug,
      "frame_wall":build_frame}[code]()\n