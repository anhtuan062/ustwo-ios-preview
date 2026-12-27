"""Small reusable head- and neck-fit pet accessories."""
from common import MeshBatch,lathe,material,root

def build_outfit(code):
    asset=root("PetOutfit"+("Hat" if code=="outfit_hat" else "Scarf"))
    if code=="outfit_hat":
        felt=material("rose",.91,"linen");trim=material("rose_light",.88,"linen");button=material("porcelain",.5)
        lathe("OutfitHat_SoftRolledBrim",[(.0,.025),(.115,.025),(.125,.035),(.122,.055),(.085,.07),(.01,.075),(.0,.025)],trim,40,asset)
        dome=MeshBatch();dome.ellipsoid((0,0,.085),(.098,.096,.075),12,20);dome.object("OutfitHat_BeretCrown",felt,asset)
        fold=MeshBatch();fold.tube([(-.08,-.01,.12),(-.045,-.03,.153),(0,-.04,.16),(.045,-.03,.153),(.08,-.01,.12)],[.004]*5,5,5);fold.object("OutfitHat_HandSeam",trim,asset)
        buttonmesh=MeshBatch();buttonmesh.ellipsoid((.04,-.035,.155),(.017,.014,.011),8,10);buttonmesh.object("OutfitHat_Button",button,asset)
    elif code=="outfit_scarf":
        wool=material("rose",.94,"linen");edge=material("rose_light",.9,"linen");batch=MeshBatch();accent=MeshBatch()
        batch.tube([(0,-.115,.035),(.08,-.08,.038),(.115,0,.045),(.08,.08,.038),(0,.115,.035),(-.08,.08,.038),(-.115,0,.045),(-.08,-.08,.038)],[.034]*8,12,4,False,False)
        batch.tube([(.055,-.102,.055),(.07,-.13,.01),(.065,-.15,-.07),(.08,-.14,-.16)],[.038,.034,.028,.012],12,5)
        batch.tube([(-.045,-.10,.055),(-.06,-.14,.005),(-.05,-.16,-.08),(-.03,-.145,-.13)],[.034,.031,.024,.009],12,5)
        batch.object("OutfitScarf_SculptedWoolWrap",wool,asset)
        for x in (-.05,-.015,.02,.055):accent.tube([(x,-.163,.00),(x-.003,-.18,-.07),(x+.01,-.17,-.12)],[.0025,.002,.001],5,3)
        accent.object("OutfitScarf_StitchedEnds",edge,asset)
    else:raise ValueError(code)
    return asset\n