"""Rigged, individually shaped cats, dogs, and rabbits for RealityKit."""
from __future__ import annotations
import math
from mathutils import Vector
import bpy
from common import MeshBatch, material, root

SPECIES={
 "Cat":{"body":(.255,.36,.235),"head":(.205,.18,.19),"leg":.17,"tail":"long","fur":"fur_ginger","accent":"fur_cream"},
 "Dog":{"body":(.285,.39,.26),"head":(.215,.205,.205),"leg":.16,"tail":"short","fur":"fur_honey","accent":"fur_cream"},
 "Rabbit":{"body":(.235,.33,.245),"head":(.185,.17,.185),"leg":.17,"tail":"short","fur":"fur_white","accent":"fur_cream"},
}

def make_rig(species, asset):
    arm=bpy.data.armatures.new(species+" miniature companion rig")
    rig=bpy.data.objects.new("PetRig",arm);bpy.context.collection.objects.link(rig);rig.parent=asset
    bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
    specs=[("Root",(0,0,0),(0,0,.22),None),
           ("Body",(0,0,.22),(0,0,.48),"Root"),
           ("Neck",(0,-.13,.42),(0,-.21,.53),"Body"),
           ("Head",(0,-.21,.53),(0,-.27,.73),"Neck"),
           ("Ear_L",(-.09,-.27,.70),(-.10,-.28,.88),"Head"),
           ("Ear_R",(.09,-.27,.70),(.10,-.28,.88),"Head"),
           ("Leg_F_L",(-.16,-.24,.29),(-.16,-.25,.08),"Body"),
           ("Leg_F_R",(.16,-.24,.29),(.16,-.25,.08),"Body"),
           ("Leg_B_L",(-.16,.24,.27),(-.16,.25,.08),"Body"),
           ("Leg_B_R",(.16,.24,.27),(.16,.25,.08),"Body"),
           ("TailBase",(0,.30,.38),(0,.46,.42),"Body"),
           ("TailTip",(0,.46,.42),(.03,.64,.52),"TailBase")]
    for name,head,tail,parent in specs:
        bone=arm.edit_bones.new(name);bone.head=head;bone.tail=tail
        if parent:bone.parent=arm.edit_bones[parent];bone.use_connect=False
    bpy.ops.object.mode_set(mode='OBJECT');rig.select_set(False)
    return rig

def add_batch(name,batch,mat,rig,bone):
    obj=batch.object(name,mat)
    group=obj.vertex_groups.new(name=bone)
    group.add(list(range(len(obj.data.vertices))),1.0,'REPLACE')
    mod=obj.modifiers.new("Gentle full body rig","ARMATURE");mod.object=rig
    obj.parent=rig;obj.matrix_parent_inverse=rig.matrix_world.inverted()
    return obj

def ear_mesh(center, direction, width, length, depth):
    center=Vector(center);axis=Vector(direction).normalized();xaxis=Vector((1,0,0))
    if abs(axis.dot(xaxis))>.94:xaxis=Vector((0,1,0))
    side=(xaxis-axis*xaxis.dot(axis)).normalized();front=axis.cross(side).normalized()
    verts=[];faces=[];rings=9;sides=12
    for k in range(rings):
        t=k/(rings-1); profile=(1-t)**.62*(.62+.38*math.sin(math.pi*t))
        for j in range(sides):
            a=math.tau*j/sides
            point=center+axis*(length*t)+side*(width*profile*math.cos(a))+front*(depth*profile*math.sin(a))
            verts.append(tuple(point))
    for k in range(rings-1):
        for j in range(sides):
            a=k*sides+j;b=k*sides+(j+1)%sides;faces.append((a,b,b+sides,a+sides))
    batch=MeshBatch();batch.add(verts,faces);return batch

def add_inner_ear(batch,center,direction,width,length):
    c=Vector(center);d=Vector(direction).normalized();side=Vector((1,0,0));front=d.cross(side).normalized()
    verts=[];faces=[];rows=8
    for i in range(rows):
        t=.13+.73*i/(rows-1);half=width*.27*math.sin(math.pi*i/(rows-1))**.65
        for j in range(3):
            x=(j-1)*half
            verts.append(tuple(c+d*(length*t)+side*x+front*(width*.43*(1-t)+.01)))
    for i in range(rows-1):faces.append((i*3,i*3+1,i*3+4,i*3+3));faces.append((i*3+1,i*3+2,i*3+5,i*3+4))
    batch.add(verts,faces)

def add_eyes(batch,eye_mat,glint_mat,head_center,head_r):
    for s in (-1,1):
        x=s*head_r[0]*.48;z=head_center[2]+head_r[2]*.04;y=head_center[1]-head_r[1]*.91
        batch.ellipsoid((x,y,z),(.025,.014,.036),9,12)

def animation_action(rig,sleeping):
    rig.animation_data_create();action=bpy.data.actions.new("ustwo_pet_idle_breathe_tail" if not sleeping else "ustwo_pet_sleep_breathe")
    rig.animation_data.action=action
    if bpy.context.scene.render.fps==0:bpy.context.scene.render.fps=24
    for frame,amount in [(1,0),(13,1),(25,0)]:
        body=rig.pose.bones["Body"];body.rotation_mode='XYZ';body.rotation_euler[0]=(.035 if sleeping else .018)*amount;body.keyframe_insert("rotation_euler",frame=frame,group="Body breath")
        tail=rig.pose.bones["TailBase"];tail.rotation_mode='XYZ';tail.rotation_euler[2]=(.08 if sleeping else .20)*math.sin(amount*math.pi);tail.keyframe_insert("rotation_euler",frame=frame,group="Tail soft sway")
        tip=rig.pose.bones["TailTip"];tip.rotation_mode='XYZ';tip.rotation_euler[2]=(-.045 if sleeping else -.12)*math.sin(amount*math.pi);tip.keyframe_insert("rotation_euler",frame=frame,group="Tail tip follow-through")
    bpy.context.scene.frame_start=1;bpy.context.scene.frame_end=24;bpy.context.scene.frame_set(1)

def build_pet(species_name, sleeping=False):
    spec=SPECIES[species_name];asset=root("Pet"+species_name+("Sleep" if sleeping else "Awake"));rig=make_rig(species_name,asset)
    fur=material(spec["fur"],.82,"linen",.035);accent=material(spec["accent"],.79,"linen",.035)
    dark=material("fur_ginger" if species_name=="Cat" else "fur_honey" if species_name=="Dog" else "fur_pink",.84)
    eye=material("eye",.2,metallic=.06);glint=material("eye_glint",.18);nosemat=material("fur_pink",.34)

    body=MeshBatch();head=MeshBatch();limbs_by_bone={name:MeshBatch() for name in ("Leg_F_L","Leg_F_R","Leg_B_L","Leg_B_R")}
    ears_by_bone={"Ear_L":MeshBatch(),"Ear_R":MeshBatch()};tail=MeshBatch();tail_tip=MeshBatch()
    markings=MeshBatch();face=MeshBatch();whiskers=MeshBatch();muzzle=MeshBatch();eyes_white=MeshBatch();nose=MeshBatch()
    body_dims=spec["body"];head_dims=spec["head"]
    body.cross_section_body([(-.37,.11,.15,.35),(-.29,.19,.21,.35),(-.15,.25,.235,.35),(.05,.255,.235,.355),(.23,.205,.205,.35),(.34,.105,.14,.345)],32)
    # Chest bib follows the connected torso surface and gives each species a clear front.
    muzzle.ellipsoid((0,-.385,.365),(.098,.012,.115),12,20)
    hc=(0,-.255,.625)
    head.ellipsoid(hc,head_dims,18,28)
    if not sleeping:
        for s in (-1,1):
            eyes_white.ellipsoid((s*.099,-.427,.635),(.033,.019,.043),10,14)
            face.ellipsoid((s*.101,-.445,.635),(.017,.012,.027),9,12)
        for s in (-1,1):eyes_white.ellipsoid((s*.094,-.455,.646),(.006,.005,.008),6,8)
    else:
        for s in (-1,1):face.tube([(s*.065,-.426,.626),(s*.10,-.441,.619),(s*.135,-.427,.626)],[.004,.005,.002],6,3)
    # Four relaxed feet, each shaped as a tapered upper leg and round grounded paw.
    for x in (-.16,.16):
        for y in (-.24,.255):
            bone=("Leg_F_" if y<0 else "Leg_B_")+("L" if x<0 else "R")
            limb=limbs_by_bone[bone]
            limb.tube([(x,y,.43),(x*1.02,y-.01,.22),(x,y-.012,.095)],[.066,.054,.038],10,5,cap_start=False,cap_end=False)
            limb.ellipsoid((x,y-.025,.082),(.083,.103,.065),12,18)
            if species_name=="Rabbit" and y>.1:limb.ellipsoid((x*1.03,y+.015,.20),(.105,.13,.105),12,16)
    # Bone weighted ears and tailored silhouettes for all three species.
    if species_name=="Cat":
        for s in (-1,1):
            center=(s*.123,-.255,.755);direction=(s*.22,-.03,1)
            e=ear_mesh(center,direction,.085,.205,.054);ears_by_bone["Ear_L" if s<0 else "Ear_R"].add(e.v,e.f)
            add_inner_ear(markings,(s*.123,-.294,.758),direction,.085,.205)
    elif species_name=="Dog":
        for s in (-1,1):
            ears_by_bone["Ear_L" if s<0 else "Ear_R"].ellipsoid((s*.195,-.235,.594),(.10,.066,.165),13,18)
            ears_by_bone["Ear_L" if s<0 else "Ear_R"].ellipsoid((s*.205,-.292,.586),(.062,.021,.115),10,14)
    else:
        for s in (-1,1):
            center=(s*.115,-.235,.734);direction=(s*.16,-.02,1)
            e=ear_mesh(center,direction,.086,.43,.047);ears_by_bone["Ear_L" if s<0 else "Ear_R"].add(e.v,e.f)
            add_inner_ear(markings,(s*.115,-.27,.74),direction,.086,.43)
    if species_name=="Dog":
        # Distinct short snout, broad soft muzzle, brow creases and chest bib.
        muzzle.ellipsoid((0,-.423,.585),(.113,.075,.082),13,18)
        nose.ellipsoid((0,-.493,.604),(.031,.018,.023),9,12)
        muzzle.ellipsoid((0,-.385,.37),(.14,.018,.16),12,18)
    elif species_name=="Rabbit":
        muzzle.ellipsoid((0,-.423,.582),(.085,.06,.065),12,16)
        nose.ellipsoid((0,-.48,.596),(.024,.018,.017),8,12)
        # Distinct split lip and two tiny front incisors.
        for s in (-1,1): muzzle.ellipsoid((s*.016,-.469,.558),(.012,.008,.015),7,9)
    else:
        for s in (-1,1):muzzle.ellipsoid((s*.044,-.407,.572),(.066,.042,.044),10,14)
        nose.ellipsoid((0,-.448,.594),(.024,.016,.017),9,12)
        face.tube([(0,-.441,.579),(0,-.438,.565),(-.028,-.43,.558)],[.003,.0025,.001],5,3)
        face.tube([(0,-.438,.565),(.028,-.43,.558)],[.0025,.001],5,3)
        # Gentle tabby bands follow the head and back; whiskers are curved, not graphic strokes.
        for s in (-1,1):
            for k in range(2):
                z=.67+k*.055;x=s*(.205-k*.012)
                markings.tube([(s*.115,-.334,z+.018),(x*.82,-.332,z),(x,-.317,z-.014)],[.009,.007,.002],7,4)
            for k in range(3):
                whiskers.tube([(s*.065,-.441,.575-k*.012),(s*.17,-.455,.581-k*.026),(s*.285,-.432,.572-k*.043)],[.003,.002,.0007],6,4)
        for z in (.68,.72,.76):
            markings.tube([(-.12,-.332,z),(-.065,-.365,z+.006),(0,-.38,z-.004),(.065,-.365,z+.006),(.12,-.332,z)],[.008,.007,.006,.007,.004],6,3)
    # Tails differ in length, carriage and tip; sleeping forms a compact curl.
    if species_name=="Cat":
        if sleeping:pts=[(0,.27,.35),(.11,.38,.30),(.18,.48,.34),(.13,.49,.43),(.02,.40,.45)]
        else:pts=[(0,.28,.36),(.05,.40,.39),(.10,.53,.49),(.22,.60,.61),(.34,.58,.69),(.38,.48,.67)]
        radii=[.082,.073,.058,.046,.029,.006] if not sleeping else [.082,.073,.058,.041,.012]
        split=3;tail.tube(pts[:split+1],radii[:split+1],12,6,cap_end=False);tail_tip.tube(pts[split:],radii[split:],12,6,cap_start=False)
    elif species_name=="Dog":
        pts=[(0,.30,.39),(.07,.40,.42),(.12,.48,.48)] if sleeping else [(0,.30,.39),(.06,.41,.40),(.16,.49,.45),(.22,.53,.50)]
        radii=[.07,.06,.045,.026][:len(pts)];split=max(1,len(pts)-2)
        tail.tube(pts[:split+1],radii[:split+1],11,5,cap_end=False);tail_tip.tube(pts[split:],radii[split:],11,5,cap_start=False)
    else:
        tail.ellipsoid((0,.35,.36),(.082,.082,.083),10,14)

    furbone=material(spec["fur"],.82,"linen",.035)
    add_batch("PetBody_RoundedSilhouette",body,furbone,rig,"Body")
    add_batch("PetHead_ExpressiveProfile",head,furbone,rig,"Head")
    for bone,limb in limbs_by_bone.items():add_batch("PetPaws_"+bone,limb,furbone,rig,bone)
    for bone,ear in ears_by_bone.items():
        if len(ear.v):add_batch("PetEar_"+bone,ear,furbone,rig,bone)
    add_batch("PetTail_WeightedCurve",tail,furbone,rig,"TailBase")
    if len(tail_tip.v):add_batch("PetTail_ArticulatedTip",tail_tip,furbone,rig,"TailTip")
    add_batch("PetMuzzle_ChestAndCheeks",muzzle,accent,rig,"Neck")
    add_batch("PetFace_EyesAndExpression",face,eye,rig,"Head")
    if len(eyes_white.v):add_batch("PetEyes_WarmIvory",eyes_white,material("fur_cream",.48),rig,"Head")
    add_batch("PetNose",nose,nosemat,rig,"Head")
    if len(markings.v):add_batch("PetMarkings_WhiskersAndEarInsides",markings,dark,rig,"Head")
    if len(whiskers.v):add_batch("PetWhiskers_FineCurves",whiskers,material("fur_cream",.75),rig,"Head")

    # Stable named attachment points are parented to deforming bones.
    for name,bone,pos in [("HeadSocket","Head",(0,-.27,.79)),("NeckSocket","Neck",(0,-.24,.50))]:
        socket=bpy.data.objects.new(name,None);bpy.context.collection.objects.link(socket);socket.empty_display_type='SPHERE';socket.empty_display_size=.035
        socket.parent=rig;socket.parent_type='BONE';socket.parent_bone=bone;socket.location=(0,0,.08 if name=="HeadSocket" else .035)
    animation_action(rig,sleeping)
    if sleeping:
        rig.pose.bones["Body"].rotation_mode='XYZ';rig.pose.bones["Body"].rotation_euler[0]=-.09
        rig.pose.bones["Head"].rotation_mode='XYZ';rig.pose.bones["Head"].rotation_euler[0]=-.11
        rig.pose.bones["Ear_L"].rotation_mode='XYZ';rig.pose.bones["Ear_L"].rotation_euler[1]=.16
        rig.pose.bones["Ear_R"].rotation_mode='XYZ';rig.pose.bones["Ear_R"].rotation_euler[1]=-.16
    return asset\n