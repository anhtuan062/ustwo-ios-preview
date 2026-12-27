"""Reproducible procedural modeling, review rendering, and runtime USDZ export."""
from __future__ import annotations
import argparse,json,os,sys,zipfile,hashlib,math
from pathlib import Path
from mathutils import Vector
import bpy
sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import clear_scene,configure_studio,camera_at,material,bevel_cube,smooth_meshes
from tree import build_tree
from pet import build_pet
from room import build_shell,build_sofa,build_rug,build_lamp,build_frame,build_item
from outfit import build_outfit

def args_from_blender():
    argv=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    parser=argparse.ArgumentParser();parser.add_argument("--target",choices=["sample","all","tree","pet","room"],default="sample");parser.add_argument("--root",default=str(Path(__file__).resolve().parents[2]))
    return parser.parse_args(argv)

def root_children(root):return [root,*list(root.children_recursive)]

def inspect_root(root):
    objs=root_children(root);mesh_objs=[o for o in objs if o.type=='MESH']
    vertices=sum(len(o.data.vertices) for o in mesh_objs);polys=sum(len(o.data.polygons) for o in mesh_objs)
    zero_faces=[(o.name,p.index,round(p.area,12)) for o in mesh_objs for p in o.data.polygons if p.area<1e-10]
    invalid=len(zero_faces)
    rigs=[o for o in objs if o.type=='ARMATURE']
    bones=sum(len(o.data.bones) for o in rigs)
    rig_check=[]
    for armature in rigs:
        covered=0;weighted=0
        for mesh_obj in mesh_objs:
            if any(mod.type=='ARMATURE' and mod.object==armature for mod in mesh_obj.modifiers):
                covered+=len(mesh_obj.data.vertices)
                for vertex in mesh_obj.data.vertices:
                    if any(mesh_obj.vertex_groups[group.group].name in armature.data.bones and group.weight>0 for group in vertex.groups):weighted+=1
        rig_check.append({"name":armature.name,"deformBones":len(armature.data.bones),"verticesWithWeight":weighted,"boundVertices":covered,"action":armature.animation_data.action.name if armature.animation_data and armature.animation_data.action else None})
    if not mesh_objs or vertices<50 or polys<40:raise RuntimeError(f"{root.name}: too little 3D geometry ({vertices} vertices, {polys} faces)")
    if invalid:raise RuntimeError(f"{root.name}: {invalid} zero-area faces {zero_faces[:12]}")
    # Blender local bounding boxes are measurable before the single USD axis conversion.
    corners=[]
    for obj in mesh_objs:
        for v in obj.bound_box:corners.append(obj.matrix_world @ Vector(v))
    lo=Vector(tuple(min(v[i] for v in corners) for i in range(3)));hi=Vector(tuple(max(v[i] for v in corners) for i in range(3)))
    dims=tuple(round(x,4) for x in (hi-lo))
    for obj in mesh_objs:
        if obj.data.polygons and not obj.data.uv_layers:raise RuntimeError(f"{root.name}: missing UV on {obj.name}")
    return {"vertices":vertices,"faces":polys,"triangles":sum(max(0,len(p.vertices)-2) for o in mesh_objs for p in o.data.polygons),"zeroAreaFaces":invalid,"boundsBlenderZUpMeters":dims,"armatures":len(rigs),"bones":bones,"skinWeightAudit":rig_check}

def setup_room_review(review_dir):
    shell=build_shell(False)
    sofa=build_sofa();sofa.location=(.20,.11,.13)
    rug=build_rug();rug.location=(.20,-.24,.132)
    lamp=build_lamp();lamp.location=(.84,.27,.13)
    frame=build_frame();frame.location=(.56,.67,.83)
    tree=build_tree(5,True);tree.location=(-.87,-.23,.13);tree.scale=(.64,.64,.64)
    cat=build_pet("Cat",False);cat.location=(.26,-.48,.14);cat.scale=(.70,.70,.70)
    # A small textured floor and studio wall only exist in the review scene, not runtime files.
    return shell,sofa,rug,lamp,frame,tree,cat

def render_samples(project_root):
    review=project_root/"tools"/"ustwo3d"/"review";source=project_root/"tools"/"ustwo3d"/"source"
    review.mkdir(parents=True,exist_ok=True);source.mkdir(parents=True,exist_ok=True)
    clear_scene();configure_studio(512);setup_room_review(review)
    views=[("hero_front",(0,-4.4,2.15),(0,.04,.79),3.25),
           ("hero_three_quarter",(3.45,-4.2,3.0),(0,.0,.82),3.35),
           ("hero_back",(0,4.7,2.05),(0,.0,.84),3.35)]
    scene=bpy.context.scene
    scene.render.image_settings.file_format='PNG'
    for name,location,target,ortho in views:
        cam=camera_at(location,target,ortho);scene.render.filepath=str(review/(name+".png"));bpy.ops.render.render(write_still=True);bpy.data.objects.remove(cam,do_unlink=True)
    scene.render.resolution_x=375;scene.render.resolution_y=812;scene.render.resolution_percentage=100
    cam=camera_at((2.0,-4.0,2.8),(0,0,.82),5.15);scene.render.filepath=str(review/"hero_375pt_thumbnail.png");bpy.ops.render.render(write_still=True)
    # Include clean single-model checks alongside the room composition.
    for stage in range(1, 6):
        clear_scene();configure_studio(512);build_tree(stage,stage>=4)
        extent=(1.30,1.55,1.85,2.15,2.45)[stage-1]
        camera_at((2.7,-3.3,2.25),(0,0,.55),extent)
        bpy.context.scene.render.filepath=str(review/f"tree_stage_{stage}.png");bpy.ops.render.render(write_still=True)
    for species in ("Cat", "Dog", "Rabbit"):
        for view, location, target, extent in [
            ("front", (0,-2.7,1.24), (0,0,.44), 1.42),
            ("three_quarter", (2.0,-2.5,1.6), (0,0,.44), 1.55),
            ("back", (0,2.8,1.28), (0,0,.44), 1.42),
        ]:
            clear_scene();configure_studio(512);build_pet(species,False)
            camera_at(location,target,extent)
            bpy.context.scene.render.filepath=str(review/f"pet_{species.lower()}_{view}.png");bpy.ops.render.render(write_still=True)
    blend=source/"UstwoMiniatureReview.blend";bpy.ops.wm.save_as_mainfile(filepath=str(blend),compress=True)
    print("REVIEW_RENDERED",*[str(p) for p in sorted(review.glob("*.png"))],sep="\n")

def validate_usdz(path):
    if not path.is_file() or path.stat().st_size<3000:raise RuntimeError(f"USDZ missing/too small: {path}")
    with zipfile.ZipFile(path) as z:
        names=z.namelist()
        scenes=[n for n in names if n.endswith((".usd",".usda",".usdc"))]
        if not scenes:raise RuntimeError(f"{path.name}: no packaged USD stage")
        if any(n.endswith((".png",".jpg",".jpeg")) for n in names):texture_count=sum(n.endswith((".png",".jpg",".jpeg")) for n in names)
        else:texture_count=0
        return {"bytes":path.stat().st_size,"zipEntries":len(names),"stage":scenes[0],"embeddedImages":texture_count,"sha256":hashlib.sha256(path.read_bytes()).hexdigest()}

def validate_usdz_roundtrip(path, extras):
    """Import the packaged stage back into Blender and verify runtime lookup names."""
    clear_scene()
    bpy.ops.wm.usd_import(filepath=str(path))
    objects=list(bpy.context.scene.objects)
    object_names={obj.name for obj in objects}
    missing=[]
    for node in extras.get("nodes", []):
        if node not in object_names:missing.append(node)
    for node in extras.get("sockets", []):
        if node not in object_names:missing.append(node)
    if extras.get("itemCode")=="frame_wall" and "ImageOpening" not in object_names:missing.append("ImageOpening")
    if extras.get("itemCode")=="lamp_warm" and "LampGlow" not in object_names:missing.append("LampGlow")
    rig_nodes=set(extras.get("rigNodes", []))
    bones={bone.name for obj in objects if obj.type=="ARMATURE" for bone in obj.data.bones}
    if rig_nodes-bones:missing.extend(sorted(rig_nodes-bones))
    if missing:raise RuntimeError(f"{path.name}: imported USD is missing named nodes {missing}")
    if extras.get("clips"):
        imported_actions=[obj.animation_data.action.name.lower().replace("_", "") for obj in objects if obj.animation_data and obj.animation_data.action]
        for clip in extras["clips"]:
            if not any(clip.lower().replace("_", "") in action for action in imported_actions):
                raise RuntimeError(f"{path.name}: imported USD is missing animation {clip}")
    return {"roundTripObjects":len(objects),"verifiedNodes":len(extras.get("nodes",[]))+len(extras.get("sockets",[]))+len(rig_nodes),"verifiedClips":len(extras.get("clips",[]))}

def export_one(build_fn,name,output_dir,manifest,extras=None):
    clear_scene();obj=build_fn();stats=inspect_root(obj)
    root_name=obj.name
    if name.startswith("UstwoLoveTree") and stats["triangles"]>30_000:
        raise RuntimeError(f"{name}: {stats['triangles']} triangles exceeds the 30k tree budget")
    if name.startswith("UstwoPet") and "Outfit" not in name:
        if stats["armatures"]!=1 or stats["bones"]<12:
            raise RuntimeError(f"{name}: expected one 12-bone pet rig")
        if any(rig["verticesWithWeight"]!=rig["boundVertices"] or not rig["action"] for rig in stats["skinWeightAudit"]):
            raise RuntimeError(f"{name}: incomplete skin weights or missing action")
    path=output_dir/(name+".usdz")
    from common import export_usdz
    export_usdz(path,obj);check=validate_usdz(path)
    round_trip=validate_usdz_roundtrip(path,extras or {})
    record={"file":path.name,"root":root_name,**stats,**check,**round_trip}
    if extras:record.update(extras)
    manifest.append(record)
    print("ASSET",json.dumps(record,ensure_ascii=False))

def build_all(project_root,target):
    output=project_root/"ios"/"UsTwo"/"Resources"/"RealityKit";output.mkdir(parents=True,exist_ok=True)
    manifest=[]
    # Existing 2D views stay in the app as load/error fallback; exported geometry is authoritative.
    if target in ("all","tree"):
        for stage in range(1,6):
            name="UstwoLoveTree" if stage==5 else f"UstwoLoveTreeStage{stage}"
            nodes=( ["TreeTrunk_YoungStem","TreeCrown_SeedlingLeaves","TreeCrown","Pot_TwoLobedLeafMakerMark"] if stage==1 else
                    ["TreeTrunk_SculptedSBranches","TreeCrown_LayeredHandShapedLeaves","TreeCrown","Pot_TwoLobedLeafMakerMark"] )
            export_one(lambda s=stage:build_tree(s,s>=4),name,output,manifest,{"kind":"love-tree","stage":stage,"scaleMeters":"authored in meters","nodes":nodes,"runtimeAnimations":["ustwo_tree_soft_canopy_sway"]})
    if target in ("all","pet"):
        for species in ("Cat","Dog","Rabbit"):
            for sleeping in (False,True):
                suffix="Sleep" if sleeping else "Awake";name=f"UstwoPet{species}{suffix}"
                export_one(lambda s=species,sl=sleeping:build_pet(s,sl),name,output,manifest,{"kind":"pet","species":species.lower(),"pose":"sleep" if sleeping else "awake","rigNodes":["Root","Body","Neck","Head","Ear_L","Ear_R","Leg_F_L","Leg_F_R","Leg_B_L","Leg_B_R","TailBase","TailTip"],"sockets":["HeadSocket","NeckSocket"],"clips":["ustwo_pet_sleep_breathe" if sleeping else "ustwo_pet_idle_breathe"]})
        for code,name in [("outfit_hat","UstwoPetOutfitHat"),("outfit_scarf","UstwoPetOutfitScarf")]:
            export_one(lambda c=code:build_outfit(c),name,output,manifest,{"kind":"pet-outfit","itemCode":code,"compatibleSpecies":["cat","dog","rabbit"],"compatiblePose":"awake-and-sleep"})
    if target in ("all","room"):
        for evening in (False,True):
            name="UstwoRoomShellEvening" if evening else "UstwoRoomShellDay"
            export_one(lambda e=evening:build_shell(e),name,output,manifest,{"kind":"room-shell","time":"evening" if evening else "day","units":"meter","upAxis":"Y"})
        names={"sofa_cream":"UstwoRoomItemSofaCream","bed_linen":"UstwoRoomItemBedLinen","table_oak":"UstwoRoomItemTableOak","bookshelf_mini":"UstwoRoomItemBookshelfMini","lamp_warm":"UstwoRoomItemLampWarm","rug_rose":"UstwoRoomItemRugRose","frame_wall":"UstwoRoomItemFrameWall"}
        for code,name in names.items():
            export_one(lambda c=code:build_item(c),name,output,manifest,{"kind":"room-item","itemCode":code,"origin":"floor contact / object pivot","units":"meter"})
    out_manifest={"schemaVersion":1,"coordinateSystem":{"runtimeUpAxis":"Y","runtimeUnits":"meter","blenderAuthoredUpAxis":"Z","conversion":"Blender USD exporter convert_orientation once; global up Y; forward -Z"},"blenderVersion":bpy.app.version_string,"assets":manifest}
    manifest_path=output/"Ustwo3DManifest.json";manifest_path.write_text(json.dumps(out_manifest,ensure_ascii=False,indent=2),encoding="utf-8")
    print("MANIFEST",manifest_path,"ASSETS",len(manifest))

def main():
    options=args_from_blender();project_root=Path(options.root).resolve()
    if options.target in ("sample","all"):
        render_samples(project_root)
    if options.target!="sample":build_all(project_root,options.target)

if __name__=="__main__":main()
