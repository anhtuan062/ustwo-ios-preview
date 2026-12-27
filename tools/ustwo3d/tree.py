"""Five recognizable age stages of the same Love Tree, built as real meshes."""
from __future__ import annotations
import math, random
from mathutils import Vector
import bpy
from common import MeshBatch, lathe, material, root

def heart_leaf_motif(batch, center, scale):
    batch.leaf(center, (0,0,1), length=scale, width=scale*.72, bend=.014, lobe=True)

def group_crown(asset):
    crown=bpy.data.objects.new("TreeCrown",None);bpy.context.collection.objects.link(crown);crown.parent=asset;crown.empty_display_type='SPHERE';crown.empty_display_size=.06
    crown_names=("TreeCrown_","Flower_")
    for obj in list(asset.children):
        if obj.name.startswith(crown_names):obj.parent=crown
    crown.rotation_mode='XYZ';crown.animation_data_create();action=bpy.data.actions.new("ustwo_tree_soft_canopy_sway");crown.animation_data.action=action
    for frame,angle in [(1,-.008),(13,.013),(25,-.008)]:
        crown.rotation_euler[1]=angle;crown.keyframe_insert("rotation_euler",frame=frame,group="Canopy sway")
    bpy.context.scene.frame_start=1;bpy.context.scene.frame_end=24;bpy.context.scene.frame_set(1)
    return crown

def build_tree(level, blooming=False, compact=False):
    stage=max(1,min(5,int(level)))
    rng=random.Random(90210 + stage*31 + (1 if compact else 0))
    asset=root(f"LoveTreeStage{stage}")
    scale=.62 if compact else 1.0
    green=material("leaf",.68); green2=material("leaf_light",.7); green3=material("leaf_dark",.76)
    bark=material("wood",.82,"wood"); bark_light=material("wood_light",.78,"wood")
    potmat=material("porcelain",.28); soilmat=material("soil",.93); mossmat=material("moss",.9)
    pink=material("rose_light",.48,"linen",.12); pink2=material("rose",.53); gold=material("honey",.46,metallic=.08)

    # Potter's flared bowl, foot, and layered lip; scale is applied as authored geometry.
    pot_profile=[(.25,0),(.28,.035),(.30,.12),(.34,.43),(.35,.48),(.33,.51),(.30,.49),(.285,.43),(.245,.13),(.22,.08),(.18,.07)]
    pot=lathe("Pot_ThrownRim",[(r*scale,z*scale) for r,z in pot_profile],potmat,56,asset)
    foot=lathe("Pot_FootRing",[(r*scale,z*scale) for r,z in [(.21,.015),(.255,.02),(.265,.055),(.25,.075)]],bark_light,48,asset)
    soil=lathe("Visible_OrganicSoil",[(r*scale,z*scale) for r,z in [(.0,.432),(.285,.432),(.29,.445),(.0,.445)]],soilmat,52,asset)
    # Fine painted rings around the hand-thrown pot and small feet.
    for idx,(z,rad) in enumerate([(.105,.30),(.145,.305),(.405,.335)]):
        lathe(f"Pot_IncisedTurnedRing_{idx+1}",[(r*scale,h*scale) for r,h in [(rad-.004,z-.004),(rad,z+.001),(rad+.004,z-.004)]],bark_light,56,asset)
    motif=MeshBatch(); motif.ellipsoid((0,-.304*scale,.267*scale),(.125*scale,.014*scale,.08*scale),8,16)
    heart_leaf_motif(motif,(0,-.322*scale,.275*scale),.19*scale)
    motif.object("Pot_TwoLobedLeafMakerMark",green,asset)

    peb=MeshBatch(); moss=MeshBatch()
    for i in range(23):
        a=rng.random()*math.tau; r=rng.uniform(.05,.265)*scale
        z=rng.uniform(.44,.47)*scale
        if i%3==0: moss.ellipsoid((r*math.cos(a),r*math.sin(a),z),(.018*scale,.014*scale,.009*scale),6,8)
        else: peb.ellipsoid((r*math.cos(a),r*math.sin(a),z),(.012*scale,.008*scale,.006*scale),7,10)
    moss.object("Soil_MossPatches",mossmat,asset);peb.object("Soil_Gravel",material("stone",.86),asset)

    if stage==1:
        # Two tender cotyledons and a slightly cracked soil rim.
        stems=MeshBatch();stems.tube([(0,0,.44*scale),(0,0,.56*scale),(0,0,.68*scale)],[.035*scale,.027*scale,.018*scale],12)
        stems.object("TreeTrunk_YoungStem",bark,asset)
        leaves=MeshBatch();leaves.leaf((0,0,.54*scale),(-.75,-.15,.65),.19*scale,.095*scale,.035*scale);leaves.leaf((0,0,.58*scale),(.76,-.08,.70),.21*scale,.10*scale,.035*scale)
        leaves.object("TreeCrown_SeedlingLeaves",green2,asset)
        bud=MeshBatch();bud.ellipsoid((0,-.008*scale,.69*scale),(.035*scale,.03*scale,.04*scale),10,14);bud.object("TreeBud",pink,asset)
        group_crown(asset)
        return asset

    # The central S stem and branch joints stay in the same place in every mature stage.
    height=[0,.56,.84,1.10,1.31,1.45][stage]*scale
    stage_gain=[0,.54,.68,.82,.93,1.0][stage]
    trunk=MeshBatch()
    trunk.tube([(0,0,.44*scale),(.015*scale,0,.62*scale),(-.015*scale,.008*scale,.82*height),(.012*scale,0,1.03*height),(-.008*scale,.01*scale,height)],[.075*scale,.066*scale,.052*scale,.04*scale,.025*scale],14,7)
    # 5 persistent main limbs; their junctions are stable as each branch length grows.
    branch_specs=[
        ((-.01,0,.65),(-.49,-.10,1.00)),((.0,.01,.72),(.48,-.14,1.12)),
        ((-.005,0,.82),(-.43,.20,1.27)),((.008,0,.89),(.42,.23,1.38)),
        ((0,.01,.97),(-.15,-.37,1.51)),((0,.01,1.00),(.17,.38,1.55))
    ]
    ends=[];branch_origins=[]
    for idx,(start,end) in enumerate(branch_specs):
        s=Vector(start);e=Vector(end);s.z*=scale;e.z*=scale
        delta=e-s;target=s+delta*stage_gain
        side=1 if idx%2 else -1
        points=[tuple(s),tuple(s+delta*.30+Vector((side*.018*scale,0,.025*scale))),tuple(s+delta*.67+Vector((side*.024*scale,.006*scale,.01*scale))),tuple(target)]
        base=.037*scale*(1-idx*.075)
        trunk.tube(points,[base,base*.76,base*.50,base*.22],10,5)
        ends.append(target);branch_origins.append(s)
    trunk.object("TreeTrunk_SculptedSBranches",bark,asset)
    # Subtle raised bark seams follow the trunk instead of a flat cylinder texture.
    grain=MeshBatch()
    for strand in range(5):
        theta=strand*math.tau/5
        grain.tube([(math.cos(theta)*(.065-.02*t)*scale,.01+math.sin(theta)*(.065-.02*t)*scale,.46*scale+t*(height-.46*scale)) for t in [i/14 for i in range(15)]],[.0035*scale]*15,5,1)
    grain.object("Bark_FineRaisedGrain",bark_light,asset)

    foliage=MeshBatch(); veins=MeshBatch(); accents=MeshBatch()
    # Each branch keeps its own cluster identity; dense near and airy silhouette layers.
    for branch_idx,end in enumerate(ends):
        branch_start=Vector(branch_specs[branch_idx][0]);branch_start.z*=scale
        anchor=branch_start+(end-branch_start)*.72
        sub_count=6 if stage>=5 else (4 if stage>=4 else (3 if stage>=3 else 2))
        for sub in range(sub_count):
            a=(sub/(sub_count-1)-.5)*1.42 if sub_count>1 else 0
            radial=Vector((math.sin(a),math.cos(a),0))
            shoot_start=anchor+radial*.018*scale
            shoot_end=end+radial*(.19*scale)+Vector((0,0,(sub-(sub_count-1)/2)*.025*scale))
            mid=shoot_start.lerp(shoot_end,.52)+radial*(.06*scale)+Vector((0,0,.035*scale))
            foliage.tube([shoot_start,mid,shoot_end],[.014*scale,.009*scale,.004*scale],7,3)
            leaf_count=5
            for leaf_i in range(leaf_count):
                # Spread leaves along the whole shoot so every branch tip joins the canopy.
                t=.13+leaf_i/(leaf_count-1)*.76
                base=shoot_start.lerp(shoot_end,t)
                side_dir=1 if leaf_i%2==0 else -1
                vec=(radial*.75+Vector((side_dir*.20,0,.48 if leaf_i%3==0 else .14))).normalized()
                length=(.16+.055*rng.random())*stage_gain*scale
                width=length*rng.uniform(.50,.66)
                leaf_center=base+vec*.015*scale
                batch=[foliage,veins,accents][rng.choices([0,1,2],[.79,.13,.08])[0]]
                batch.leaf(leaf_center,vec,length,width,rng.uniform(.012,.035)*scale)
                veins.tube([leaf_center,leaf_center+vec*length*.48,leaf_center+vec*length*.92],[.0021*scale,.0017*scale,.0007*scale],4,1)
    foliage.object("TreeCrown_LayeredHandShapedLeaves",green,asset)
    veins.object("TreeLeaves_QuietVeins",green3,asset)
    accents.object("TreeCrown_SunlitYoungLeaves",green2,asset)

    # Visible flowers only appear at the last two levels. Buds and open five-petal flowers coexist.
    if stage>=4 or blooming:
        flowerpetal=MeshBatch();flowercore=MeshBatch();buds=MeshBatch()
        flower_count=5 if stage==4 else 7
        for i in range(flower_count):
            branch_index=i%len(ends);branch=ends[branch_index]
            origin=branch_origins[branch_index]
            t=.80+.16*((i//len(ends))%2)
            orbit=i*2.399
            p=origin.lerp(branch,t)+Vector((math.cos(orbit)*.07*scale,math.sin(orbit)*.07*scale,rng.uniform(-.025,.055)*scale))
            if stage==4 and i%3!=0:
                buds.ellipsoid(p,(.027*scale,.025*scale,.036*scale),7,9);continue
            for j in range(5):
                a=math.tau*j/5+i*.31
                flowerpetal.ellipsoid(p+Vector((math.cos(a)*.029*scale,math.sin(a)*.023*scale,.012*scale)),(.029*scale,.020*scale,.013*scale),7,10)
            flowercore.ellipsoid(p+Vector((0,-.002*scale,.021*scale)),(.013*scale,.013*scale,.010*scale),7,9)
        flowerpetal.object("Flower_Clumps_RosePetals",pink,asset)
        flowercore.object("Flower_GoldenCenters",gold,asset)
        buds.object("Flower_ClosedBlushBuds",pink2,asset)
    group_crown(asset)
    return asset\n