"""Shared Blender helpers for reproducible UsTwo miniature assets.

All geometry is authored in meters in Blender's Z-up space. The USD exporter
converts the finished selection once to a Y-up USD stage for RealityKit.
"""
from __future__ import annotations

import math
import random
from mathutils import Vector
import bpy

PALETTE = {
    "cream": (0.91, 0.84, 0.73, 1), "porcelain": (0.95, 0.91, 0.84, 1),
    "espresso": (0.20, 0.11, 0.09, 1), "wood": (0.48, 0.29, 0.16, 1),
    "wood_light": (0.68, 0.46, 0.28, 1), "wood_dark": (0.31, 0.19, 0.12, 1),
    "leaf": (0.20, 0.36, 0.25, 1), "leaf_light": (0.34, 0.50, 0.33, 1),
    "leaf_dark": (0.12, 0.25, 0.18, 1), "soil": (0.22, 0.15, 0.11, 1),
    "moss": (0.35, 0.43, 0.28, 1), "stone": (0.57, 0.52, 0.44, 1),
    "rose": (0.70, 0.34, 0.36, 1), "rose_light": (0.89, 0.56, 0.57, 1),
    "honey": (0.82, 0.57, 0.27, 1), "linen": (0.85, 0.78, 0.67, 1),
    "linen_light": (0.94, 0.88, 0.78, 1), "sage": (0.39, 0.48, 0.37, 1),
    "fur_ginger": (0.68, 0.32, 0.15, 1), "fur_ginger_light": (0.84, 0.48, 0.25, 1),
    "fur_cream": (0.89, 0.79, 0.64, 1), "fur_honey": (0.73, 0.49, 0.25, 1),
    "fur_white": (0.91, 0.87, 0.77, 1), "fur_pink": (0.76, 0.42, 0.42, 1),
    "eye": (0.12, 0.10, 0.09, 1), "eye_glint": (1.0, 0.93, 0.78, 1),
    "metal": (0.58, 0.43, 0.28, 1), "glass_day": (0.31, 0.52, 0.57, 1),
    "glass_night": (0.16, 0.23, 0.35, 1), "wall": (0.79, 0.72, 0.61, 1),
    "wall_side": (0.68, 0.61, 0.53, 1), "rug": (0.69, 0.42, 0.42, 1),
    "lamp": (0.96, 0.71, 0.40, 1), "paper": (0.84, 0.72, 0.55, 1),
}

def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for data in bpy.data.meshes:
        if data.users == 0: bpy.data.meshes.remove(data)
    for data in bpy.data.curves:
        if data.users == 0: bpy.data.curves.remove(data)

def _texture(name, rgba, kind):
    """Small tiled color texture with restrained wood/linen variation."""
    size = 128
    image = bpy.data.images.new("USTWO_TEX_" + name, width=size, height=size, alpha=False)
    seed = sum(ord(c) for c in name) * 73
    rng = random.Random(seed)
    base = rgba[:3]
    pix = []
    for y in range(size):
        for x in range(size):
            wave = math.sin(x * 0.19 + math.sin(y * 0.11) * 1.8) * 0.018
            if kind == "linen":
                wave += (0.022 if (x % 7 == 0 or y % 7 == 0) else -0.004)
            elif kind == "wood":
                wave += math.sin(y * 0.055 + x * 0.004) * 0.045 + math.sin(y * 0.23) * 0.012
            else:
                wave += rng.uniform(-0.009, 0.009)
            for channel in range(3): pix.append(max(0, min(1, base[channel] * (1 + wave))))
            pix.append(1.0)
    image.pixels.foreach_set(pix)
    image.pack()
    return image

def material(name, roughness=0.72, texture_kind=None, subsurface=0.0, metallic=0.0):
    existing=bpy.data.materials.get("Ustwo_"+name)
    if existing:return existing
    color = PALETTE[name]
    mat = bpy.data.materials.new("Ustwo_" + name)
    mat.diffuse_color = color
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Subsurface Weight" in bsdf.inputs: bsdf.inputs["Subsurface Weight"].default_value = subsurface
    if texture_kind:
        img = _texture(name, color, texture_kind)
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = img
        tex.interpolation = "Linear"
        mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = color
    return mat

class MeshBatch:
    """Accumulate disconnected sculptural surfaces into one efficient mesh."""
    def __init__(self): self.v, self.f = [], []
    def add(self, vertices, faces):
        offset = len(self.v)
        self.v.extend(tuple(v) for v in vertices)
        self.f.extend(tuple(offset + i for i in face) for face in faces)
    def ellipsoid(self, center, radii, rings=12, segments=20):
        c, r = Vector(center), Vector(radii)
        verts=[]; faces=[]
        verts.append((c.x,c.y,c.z-r.z));ring_starts=[]
        for j in range(1,rings):
            phi=-math.pi/2+math.pi*j/rings
            ring_starts.append(len(verts))
            for i in range(segments):
                theta=2*math.pi*i/segments
                verts.append((c.x+r.x*math.cos(phi)*math.cos(theta), c.y+r.y*math.cos(phi)*math.sin(theta), c.z+r.z*math.sin(phi)))
        top=len(verts);verts.append((c.x,c.y,c.z+r.z))
        first=ring_starts[0]
        for i in range(segments):
            faces.append((0,first+(i+1)%segments,first+i))
        for j in range(len(ring_starts)-1):
            lower=ring_starts[j];upper=ring_starts[j+1]
            for i in range(segments):
                a=lower+i;b=lower+(i+1)%segments
                faces.append((a,b,upper+(i+1)%segments,upper+i))
        last=ring_starts[-1]
        for i in range(segments):faces.append((top,last+i,last+(i+1)%segments))
        self.add(verts,faces)
    def cross_section_body(self, sections, segments=28):
        """A single softly tapered animal torso built from connected oval rings."""
        verts=[];faces=[]
        for y,rx,rz,cz in sections:
            for i in range(segments):
                a=math.tau*i/segments
                verts.append((rx*math.cos(a),y,cz+rz*math.sin(a)))
        for k in range(len(sections)-1):
            for i in range(segments):
                a=k*segments+i;b=k*segments+(i+1)%segments
                faces.append((a,a+segments,b+segments,b))
        front_center=len(verts);verts.append((0,sections[0][0],sections[0][3]))
        back_center=len(verts);verts.append((0,sections[-1][0],sections[-1][3]))
        back_start=(len(sections)-1)*segments
        for i in range(segments):
            ni=(i+1)%segments
            faces.append((front_center,i,ni))
            faces.append((back_center,back_start+ni,back_start+i))
        self.add(verts,faces)
    def tube(self, points, radii, sides=10, steps_per_segment=5, cap_start=True, cap_end=True):
        pts=[Vector(p) for p in points]
        if len(pts)<2:return
        samples=[]; rs=[]
        for k in range(len(pts)-1):
            p0=pts[max(0,k-1)]; p1=pts[k]; p2=pts[k+1]; p3=pts[min(len(pts)-1,k+2)]
            for s in range(steps_per_segment):
                t=s/steps_per_segment
                q=0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t*t*t)
                samples.append(q)
                a=radii[k]; b=radii[k+1]; rs.append(a+(b-a)*t)
        samples.append(pts[-1]); rs.append(radii[-1])
        verts=[]; faces=[]
        for i,p in enumerate(samples):
            tangent=(samples[min(i+1,len(samples)-1)]-samples[max(i-1,0)]).normalized()
            basis=Vector((0,0,1))
            if abs(tangent.dot(basis))>.92:basis=Vector((1,0,0))
            u=tangent.cross(basis).normalized(); v=tangent.cross(u).normalized()
            for j in range(sides):
                angle=2*math.pi*j/sides
                off=(u*math.cos(angle)+v*math.sin(angle))*rs[i]
                verts.append(tuple(p+off))
        for i in range(len(samples)-1):
            for j in range(sides):
                a=i*sides+j; b=i*sides+(j+1)%sides
                faces.append((a,b,b+sides,a+sides))
        if cap_start or cap_end:
            start_center=len(verts);verts.append(tuple(samples[0]))
            end_center=len(verts);verts.append(tuple(samples[-1]))
            for j in range(sides):
                if cap_start:faces.append((start_center,(j+1)%sides,j))
                a=(len(samples)-1)*sides+j;b=(len(samples)-1)*sides+(j+1)%sides
                if cap_end:faces.append((end_center,a,b))
        self.add(verts,faces)
    def leaf(self, center, direction, length, width, bend=0.035, lobe=False):
        c=Vector(center); d=Vector(direction).normalized()
        side=d.cross(Vector((0,1,0)))
        if side.length<.08: side=d.cross(Vector((0,0,1)))
        side.normalize(); normal=side.cross(d).normalized()
        if lobe:
            # Two rounded shoulders and an inward cleft give the recurring motif.
            outline=[(-.50,.12),(-.48,.34),(-.32,.48),(-.16,.47),(0,.29),(.16,.47),(.32,.48),(.48,.34),(.50,.12),(.42,-.08),(.27,-.27),(0,-.52),(-.27,-.27),(-.42,-.08)]
            verts=[tuple(c+normal*bend)]
            for x,z in outline: verts.append(tuple(c+side*(x*width)+d*(z*length)+normal*(bend*(1-abs(x)*.55))))
            faces=[]
            for i in range(len(outline)):faces.append((0,1+i,1+(i+1)%len(outline)))
            self.add(verts,faces)
            return
        # A modest 9×5 grid keeps the authored leaf surface curved while
        # leaving enough triangle budget for a denser mature canopy on XS.
        rows=8; cols=4; verts=[]; faces=[]
        for i in range(rows):
            t=i/(rows-1)
            # Narrow petiole, full middle, twin-tip heart contour at the end.
            profile=(math.sin(math.pi*(0.06+0.88*t))**0.72)*(0.62+0.48*t)
            if t>.84: profile*=0.72+0.28*math.sin((1-t)/.16*math.pi/2)
            for j in range(cols):
                u=(j/(cols-1))*2-1
                point=c+d*(length*t)+side*(width*profile*u)+normal*(bend*(4*u*u-1)*math.sin(math.pi*t)+0.018*math.sin(math.pi*t))
                verts.append(tuple(point))
        for i in range(rows-1):
            for j in range(cols-1):
                a=i*cols+j; faces.append((a,a+1,a+1+cols,a+cols))
        self.add(verts,faces)
    def object(self,name,mat,parent=None,uv=True):
        if not self.v or not self.f:return None
        mesh=bpy.data.meshes.new(name); mesh.from_pydata(self.v,[],self.f); mesh.update()
        obj=bpy.data.objects.new(name,mesh); bpy.context.collection.objects.link(obj)
        obj.data.materials.append(mat)
        for poly in mesh.polygons:poly.use_smooth=True
        if uv and len(mesh.polygons):
            bpy.ops.object.select_all(action="DESELECT"); obj.select_set(True); bpy.context.view_layer.objects.active=obj
            try:bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(island_margin=.015); bpy.ops.object.mode_set(mode="OBJECT")
            except Exception:
                if obj.mode!="OBJECT":bpy.ops.object.mode_set(mode="OBJECT")
        if parent: obj.parent=parent
        return obj

def lathe(name, profile, mat, segments=48, parent=None):
    verts=[]; faces=[];offsets=[]
    for radius,z in profile:
        if abs(radius)<1e-9:
            offsets.append(len(verts));verts.append((0,0,z))
        else:
            offsets.append(len(verts))
            for i in range(segments):
                a=math.tau*i/segments; verts.append((radius*math.cos(a),radius*math.sin(a),z))
    for j in range(len(profile)-1):
        r1=profile[j][0];r2=profile[j+1][0];o1=offsets[j];o2=offsets[j+1]
        if abs(r1)<1e-9 and abs(r2)<1e-9:continue
        for i in range(segments):
            ni=(i+1)%segments
            if abs(r1)<1e-9:faces.append((o1,o2+i,o2+ni))
            elif abs(r2)<1e-9:faces.append((o2,o1+i,o1+ni))
            else:
                a=o1+i;b=o1+ni;faces.append((a,b,o2+ni,o2+i))
    batch=MeshBatch();batch.add(verts,faces);return batch.object(name,mat,parent)

def bevel_cube(name, location, dimensions, mat, bevel=.03, parent=None, segments=4):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj=bpy.context.object;obj.name=name;obj.data.name=name;obj.dimensions=dimensions;bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if parent: obj.parent=parent
    obj.data.materials.append(mat)
    ensure_uv(obj)
    mod=obj.modifiers.new("Hand softened edges","BEVEL");mod.width=bevel;mod.segments=segments
    mod2=obj.modifiers.new("Corner normals","WEIGHTED_NORMAL");mod2.keep_sharp=True
    return obj

def cylinder_between(name,a,b,radius,mat,parent=None,vertices=24):
    a,b=Vector(a),Vector(b);d=b-a
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=d.length, location=(a+b)/2)
    obj=bpy.context.object;obj.name=name;obj.rotation_mode='QUATERNION';obj.rotation_quaternion=d.to_track_quat('Z','Y');obj.data.materials.append(mat);ensure_uv(obj)
    bevel=obj.modifiers.new("Soft rim","BEVEL");bevel.width=min(radius*.18,.018);bevel.segments=3
    obj.modifiers.new("Weighted corner normals","WEIGHTED_NORMAL")
    if parent:obj.parent=parent
    return obj

def ensure_uv(obj):
    if obj.type!='MESH' or obj.data.uv_layers:return
    bpy.ops.object.select_all(action='DESELECT');obj.select_set(True);bpy.context.view_layer.objects.active=obj
    bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.uv.smart_project(island_margin=.015);bpy.ops.object.mode_set(mode='OBJECT')

def root(name):
    obj=bpy.data.objects.new(name,None);bpy.context.collection.objects.link(obj);obj.empty_display_type='CIRCLE';obj.empty_display_size=.08;return obj

def smooth_meshes():
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH':
            for poly in obj.data.polygons:poly.use_smooth=True

def export_usdz(path, root_obj):
    bpy.ops.object.select_all(action='DESELECT')
    selected=[root_obj]
    selected.extend(o for o in bpy.context.scene.objects if o is not root_obj and (o.parent==root_obj or o.parent in root_obj.children_recursive))
    for obj in selected:obj.select_set(True)
    bpy.context.view_layer.objects.active=root_obj
    bpy.ops.wm.usd_export(filepath=str(path), selected_objects_only=True, export_animation=True,
        export_hair=False, export_uvmaps=True, export_normals=True, export_materials=True,
        export_armatures=True, only_deform_bones=False, export_shapekeys=True,
        convert_orientation=True, export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y',
        export_textures_mode='NEW', overwrite_textures=True, relative_paths=True,
        merge_parent_xform=False, convert_scene_units='METERS', meters_per_unit=1.0,
        export_lights=False, export_cameras=False, export_curves=True, triangulate_meshes=True)
    if not path.exists() or path.stat().st_size<1500:raise RuntimeError(f"USDZ export missing or implausibly small: {path}")

def scene_defaults(resolution=512):
    scene=bpy.context.scene
    scene.render.engine='BLENDER_EEVEE'
    scene.render.resolution_x=resolution;scene.render.resolution_y=resolution;scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG';scene.render.image_settings.color_mode='RGBA'
    scene.render.film_transparent=False
    scene.render.image_settings.color_depth='8'
    scene.view_settings.view_transform='AgX'
    scene.render.engine='BLENDER_EEVEE';scene.eevee.taa_render_samples=24
    world=bpy.data.worlds.new('Ustwo soft studio') if not bpy.data.worlds else bpy.data.worlds[0]
    scene.world=world;world.use_nodes=True;world.node_tree.nodes['Background'].inputs['Color'].default_value=(0.22,0.20,0.18,1);world.node_tree.nodes['Background'].inputs['Strength'].default_value=.55
    return scene

def area_light(name, location, energy, size, color, target=(0,0,.5)):
    data=bpy.data.lights.new(name,'AREA');data.energy=energy;data.shape='DISK';data.size=size;data.color=color
    obj=bpy.data.objects.new(name,data);bpy.context.collection.objects.link(obj);obj.location=location;obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler();return obj

def camera_at(location,target,ortho=3.3,resolution=512):
    data=bpy.data.cameras.new('Review camera');cam=bpy.data.objects.new('Review camera',data);bpy.context.collection.objects.link(cam)
    cam.location=location;cam.rotation_euler=(Vector(target)-cam.location).to_track_quat('-Z','Y').to_euler();data.type='ORTHO';data.ortho_scale=ortho
    bpy.context.scene.camera=cam
    return cam

def configure_studio(resolution=512):
    scene_defaults(resolution)
    area_light('Key softbox',(-3.5,-4.0,5.5),520,4.0,(1.0,.82,.68))
    area_light('Cool fill',(4.0,-1.0,3.2),270,3.0,(.70,.82,1.0))
    area_light('Warm rim',(0.5,3.0,4.3),420,2.7,(1.0,.73,.48))
    floor=bevel_cube('Studio matte ground',(0,0,-.12),(20,20,.12),material('cream',.88),.0)
    return floor\n