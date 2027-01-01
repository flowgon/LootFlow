"""Original Dungeon chase illustrations. Build the bottom-up BGRA atlas offline."""
import math
import struct
from functools import lru_cache
from pathlib import Path

W, H, S = 256, 80, 3


@lru_cache(None)
def rgb(ink):
    return tuple(bytes.fromhex(ink))


def mix(a, b, t):
    return tuple(round(x+(y-x)*t) for x, y in zip(a, b))


class Canvas:
    """Small supersampled polygon painter, in tile coordinates."""
    def __init__(self, sky, horizon):
        self.rows = [[mix(rgb(sky), rgb(horizon), min(1, y/(S*59)))]*(W*S)
                     for y in range(H*S)]

    def poly(self, ink, *xy):
        points = list(zip(xy[::2], xy[1::2]))
        edges = list(zip(points, points[1:]+points[:1]))
        start = max(0, math.floor(min(xy[1::2])*S))
        end = min(H*S, math.ceil(max(xy[1::2])*S))
        for k in range(start, end):
            y = (k+.5)/S
            xs = sorted(max(0, min(W*S, math.ceil((a+(y-b)*(c-a)/(d-b))*S-.5)))
                        for (a, b), (c, d) in edges if (b > y) != (d > y))
            for l, r in zip(xs[::2], xs[1::2]):
                self.rows[k][l:r] = [rgb(ink)]*(r-l)

    def box(self, ink, x, y, w, h):
        self.poly(ink, x,y, x+w,y, x+w,y+h, x,y+h)

    def disc(self, ink, x, y, r):
        self.poly(ink, *(v for i in range(48) for v in
                         (x+r*math.cos(i*math.pi/24), y+r*math.sin(i*math.pi/24))))

    def glow(self, ink, x, y, r, strength):
        for j in range(max(0, int((y-r)*S)), min(H*S, int((y+r)*S))):
            row = self.rows[j]
            dy = ((j+.5)/S-y)**2
            for i in range(max(0, int((x-r)*S)), min(W*S, int((x+r)*S))):
                t = 1-(dy+((i+.5)/S-x)**2)/(r*r)
                if t > 0:
                    row[i] = mix(row[i], rgb(ink), strength*t**3)

    def peaks(self, ink, *xy):
        self.poly(ink, *xy, W,H, 0,H)

    def pine(self, ink, x, y, h):
        self.box(ink, x-1,y-h*.6,2,h*.6)
        for i in range(3):
            w = h*(.09+.035*i)
            t = y-h+i*h*.21
            self.poly(ink, x,t, x+w,t+h*.39, x,t+h*.34, x-w,t+h*.39)

    def lights(self, ink, n=26):
        for i in range(n):
            x, y = (i*47+116)%W, (i*i*13+7*i+11)%53
            self.disc(ink, x,y,.45+(i%4)*.16)

    def finish(self):
        # A continuous shadow keeps white labels legible without a hard seam.
        for y in range(H):
            out = bytearray()
            for x in range(W):
                pixels = [v for row in self.rows[y*S:(y+1)*S] for v in row[x*S:(x+1)*S]]
                color = tuple(sum(ch)/(S*S) for ch in zip(*pixels))
                shade = min(1,max(0,(y-25)/43))
                shadow = .91*shade**2*(3-2*shade)
                left = .65*max(0,1-x/170)
                tint = mix(color, (12,18,26), max(left,shadow))
                out.extend((*tint[::-1],255))
            yield bytes(out)


def pass_at_dusk():
    c = Canvas("325580","f3bb79")
    c.lights("ffedbc")
    c.glow("ffbe70",165,35,55,.8)
    c.disc("fff4b4",165,35,21)
    c.peaks("846780",0,34, 48,15, 103,42, 138,27, 172,49, 224,10, 256,22)
    c.peaks("334663",0,12, 72,26, 107,12, 151,50, 201,30, 229,7, 256,16)
    c.poly("a3aabc",86,21,107,12,126,29,111,22,105,24,101,19)
    c.poly("d7bba5",200,31,229,7,219,24,215,21)
    c.peaks("192c44",0,24, 98,35, 155,54, 256,27)
    for x in (11,37,44,74,130,214,220,236,252):
        c.pine("14223a",x,54,15+x%31)
    return c


def forge():
    c = Canvas("461c30","ff6b22")
    c.glow("ffca47",170,44,60,1)
    c.peaks("943c35",0,32,55,14,92,42,137,19,168,51,222,21,256,33)
    c.peaks("291829",0,21,60,4,91,20,110,12,143,45,199,49,226,11,256,15)
    for x,h in ((138,19),(157,7),(183,7),(202,19)):
        c.box("3e1a25",x,h,12,49)
        c.poly("211523",x-3,h+8,x,h-5,x+6,h+5,x+12,h-5,x+15,h+8)
        c.box("f67b2f",x+5,h+11,2,12)
        c.box("1d1421",x-2,h+6,16,4)
    c.poly("251623",146,56,146,32,166,19,186,19,206,32,206,56)
    c.poly("cf4726",159,56,159,35,176,25,193,35,193,56)
    c.poly("30131c",162,56,162,36,176,28,190,36,190,56)
    c.poly("ffaa25",167,55,167,40,176,32,185,40,185,55)
    c.poly("ffec77",174,52,170,41,176,46,181,37,182,54)
    c.glow("ff9226",176,48,20,.6)
    for x in (13,102,226):
        for i in range(10):
            y = i*5
            c.box("261327",x+i*2,y,4 if i%2 else 2,6)
    c.lights("ffd26a",38)
    return c


def falls():
    c = Canvas("224374","64f8db")
    c.glow("d4ffff",158,7,58,.8)
    c.peaks("3a7292",0,23,71,7,105,24,133,19,194,16,231,3,256,11)
    for x,w,y in ((120,9,21),(142,31,18),(176,6,17)):
        c.poly("9cecd9",x,y,x+w,y-2,x+w+3,57,x-4,57)
        c.poly("efffef",x,y,x+w*.35,y-1,x+1,51)
        c.poly("4fbac0",x+w*.7,y-1,x+w*.89,y-1,x+w,45)
    c.peaks("173454",0,17,68,4,102,28,119,51,173,54,207,21,233,6,256,13)
    for x,y,h,d in ((86,49,32,-14),(101,51,23,8),(204,53,43,9),(221,55,24,17),(193,55,27,-10)):
        c.poly("9974ed",x-9,y,x+d-7,y-h+10,x+d,y-h,x+d+7,y-h+7,x+8,y)
        c.poly("ffc6fd",x+d-7,y-h+10,x+d,y-h,x+d+7,y-h+7,x+d-1,y-h+13)
        c.poly("5d53c2",x+d-1,y-h+13,x+d+7,y-h+7,x+8,y,x+1,y)
        c.poly("f799e9",x-9,y,x+d-7,y-h+10,x+d-1,y-h+13)
    c.glow("88fffd",151,48,39,.7)
    c.lights("f5e6ff")
    return c


def tower(c, x, y, w, wall, roof, light):
    c.box(wall,x-w/2,y,w,64-y)
    c.poly(roof,x-w*.76,y+2,x,y-w*1.35,x+w*.76,y+2)
    c.box(roof,x-w*.58,y+4,w*1.16,2)
    for i in (-1,1):
        c.box(light,x+i*w*.18-1,y+9,2,5)


def keep():
    c = Canvas("242853","b2a1ed")
    c.lights("bbbfff")
    c.glow("beceff",159,25,50,.9)
    c.disc("fff8e1",159,25,21)
    c.peaks("665c94",0,15,50,36,82,20,133,46,175,38,235,18,256,12)
    c.peaks("423765",0,12,108,30,138,55,211,37,256,25)
    for x,y,w in ((150,30,10),(181,21,13),(205,34,10),(164,37,16),(193,30,12)):
        tower(c,x,y,w,"211e3e","191831","ffcf76")
    c.peaks("10172a",0,39,99,47,136,51,157,42,199,46,221,53,256,30)
    for x in (10,48,81,98,122,222,235,248,255):
        c.pine("121629",x,52,15+x%36)
    for x,y in ((119,16),(127,12),(135,22)):
        c.poly("221f3c",x-5,y-2,x,y,x+5,y-2,x,y+2)
    return c


def temple(c, x, y, ink, rim, light):
    for i in range(5):
        w = 17+7*i
        c.box(ink,x-w,y+6*i,w*2,8)
        c.box(rim,x-w,y+6*i,w*2,1.3)
    c.box(ink,x-12,y-11,24,12)
    c.box(rim,x-15,y-13,30,3)
    c.box(ink,x-16,y-15,32,3)
    c.box(light,x-3,y-8,6,8)
    c.poly(ink,x-5,y,x+5,y,x+14,y+32,x-14,y+32)
    for i in range(10):
        w = 3+i*.8
        c.box(rim,x-w,y+i*3,w*2,1)
    for a in (-1,1):
        c.poly(ink,x+a*11,y-13,x+a*19,y-22,x+a*17,y-13)


def jungle():
    c = Canvas("17535e","8deab1")
    c.glow("caffbd",176,25,49,.95)
    c.peaks("398886",0,24,63,12,139,39,170,25,190,41,227,11,256,13)
    temple(c,174,28,"123c46","36917b","c5ffab")
    c.glow("82ffa6",174,24,13,.85)
    for x,y in ((46,21),(106,12),(225,10),(246,28)):
        c.poly("102733",x-12,65,x+2,y,x+6,y,x-1,70)
        for i in range(7):
            c.disc("102733",x+i*8-22,y-i%3*7-8,11+i%4)
        for i in range(4):
            u = x+i*8-17
            c.poly("102733",u,0,u+3,0,u+2,y+5+i*4,u,y+1+i*4)
    c.lights("cfff95")
    return c


def desert():
    c = Canvas("bc503a","ffcf67")
    c.glow("ffdb65",146,33,60,.85)
    c.disc("fff1a7",146,33,22)
    c.peaks("ce6939",0,30,63,16,107,37,164,50,208,34,256,17)
    temple(c,187,27,"6c302e","ec8b42","ffdf67")
    for x,y in ((70,11),(110,23),(230,14)):
        c.poly("482335",x-9,60,x-5,y+5,x,y-5,x+5,y+5,x+9,60)
        c.box("ef8250",x-4,y+11,8,2)
        c.poly("ffd065",x,y+1,x+2,y+5,x,y+9,x-2,y+5)
    c.peaks("76362a",0,42,73,30,168,56,216,43,256,36)
    return c

def ruins():
    c = Canvas("437c71","f7e99d")
    c.glow("fffaac",174,18,53,.85)
    c.peaks("548d6d",0,18,78,6,150,45,205,27,256,2)
    for x,y in ((68,10),(108,28),(142,15),(166,15),(197,24),(227,6)):
        c.box("3b5750",x,y,13,57)
        c.box("67846d",x,y,4,48)
        c.box("253f3c",x-3,y-3,19,6)
        c.box("85ae72",x-4,y-4,21,2)
    c.poly("344a47",136,12,160,1,190,12)
    c.box("506455",188,17,28,4)
    for x in (4,31,45,85,219,252):
        c.disc("193932",x,4,16)
        c.pine("193932",x,61,23+x%21)
    c.lights("fff69c")
    return c


def harbor():
    c = Canvas("0f233e","e5995a")
    c.glow("ffa346",176,34,58,.92)
    c.peaks("55505c",0,15,58,27,94,10,150,46,256,22)
    c.box("276171",0,49,W,31)
    for i in range(10):
        c.box("ffbb68",130+i*19%62,50+i*1.6,4+i%6,1)
    for x,y in ((142,23),(170,7),(195,17)):
        c.box("281b28",x,y,2,47)
        c.poly("c9583f",x,y,x+14,y+3,x,y+5)
        c.poly("ffdb9c",x-10,y+7,x+9,y+7,x+6,30,x-13,33)
        c.poly("953c32",x-13,34,x+7,31,x+10,41,x-9,43)
    c.poly("261b26",113,38,151,44,210,37,201,53,134,53)
    for x in range(138,205,8):
        c.box("ffbc57",x,45,3,2)
    c.peaks("151b29",0,24,75,10,100,47,146,69,215,48,236,14,256,4)
    c.poly("111723",0,0,256,0,238,24,216,7,209,14,165,1,126,9,119,23,94,11,0,40)
    return c


def monastery():
    c = Canvas("762a3c","ffe197")
    c.glow("ffa760",167,31,60,.75)
    c.disc("ffe6a4",167,31,17)
    c.peaks("a95648",0,23,55,31,86,19,160,46,214,21,256,26)
    for x in (126,213):
        tower(c,x,23,15,"5d3437","381827","ffca65")
    c.box("472537",123,37,96,23)
    c.poly("361929",132,42,170,13,208,42)
    c.disc("ffbf64",170,32,8)
    c.box("783334",169,24,2,16)
    c.box("783334",162,30,16,2)
    for x in (104,225):
        c.box("27192a",x,0,3,64)
        c.poly("b32035",x+3,6,x+18,6,x+18,29,x+11,37,x+3,29)
        c.poly("ffe393",x+11,11,x+14,21,x+11,26,x+8,21)
    return c


def burning_city():
    c = Canvas("492240","ff7837")
    c.glow("ffb333",174,41,59,1)
    for x in range(27,251,17):
        c.poly("ffba41",x-9,54,x+2,15+x%20,x+3,37,x+10,26,x+7,55)
        c.poly("ffeb85",x-6,54,x-1,33+x%11,x+2,53)
    for x in (29,54,93,123,137,161,188,216,232,255):
        tower(c,x,21+x%23,11+x%7,"361c31","24172a","ff8435")
    c.lights("ffc366",47)
    return c


def cavern():
    c = Canvas("0e3142","57e08a")
    c.glow("d4ff70",177,36,49,.86)
    c.peaks("208069",0,38,58,17,108,33,157,48,215,20,256,31)
    for x in range(0,256,16):
        c.poly("102c35",x-20,0,x,7+(x*19)%23,x+4,0)
    for x,y,w in ((96,38,18),(129,27,13),(204,20,23),(186,35,12),(228,36,18)):
        c.poly("143547",x-5,58,x-2,y,x+1,y,x+6,58)
        c.disc("137071",x,y,w*.6)
        c.poly("17beb0",x-w,y,x-5,y-w*.63,x+5,y-w*.57,x+w,y)
        c.poly("bcffb9",x-w,y,x+w,y,x,y+4)
    c.lights("dcff91",36)
    return c


def necropolis():
    c = Canvas("25214d","6ed7ec")
    c.glow("8ceaf5",175,37,60,.92)
    for x in (75,97,128,156,190,211,242):
        tower(c,x,22+x%17,13,"253154","161e39","81fffe")
    c.poly("131d37",135,57,135,33,174,10,212,33,212,57)
    for x in (156,174,192):
        c.poly("82e9fc",x-4,48,x-4,34,x,26,x+4,34,x+4,48)
        c.box("294984",x,33,1,20)
        c.glow("42f7ff",x,38,18,.45)
    c.lights("91ece7")
    return c


def atlas():
    scenes = [pass_at_dusk, forge, falls, keep, jungle, desert,
              ruins, harbor, monastery, burning_city, cavern, necropolis]
    pixels = bytearray(struct.pack("<BBB9xHHBB", 0, 0, 2, 512, 512, 32, 8))
    # File origin is bottom left. Texture coordinates start at the top left.
    pixels.extend(bytes(512*(512-6*H)*4))
    for i in range(len(scenes)-2, -1, -2):
        pair = zip(scenes[i]().finish(), scenes[i+1]().finish())
        for left, right in reversed(list(pair)):
            pixels.extend(left+right)
    return bytes(pixels)


if __name__ == "__main__":
    (Path(__file__).resolve().parents[1] / "src/Media/Dungeons.tga").write_bytes(atlas())
