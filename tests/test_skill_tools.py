import io, pathlib, plistlib, struct, sys, tempfile, unittest, zipfile
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'tools'))
import audit, manifest


def pe_fixture(machine, magic):
    opt=bytearray(112 if magic==0x20b else 96)
    struct.pack_into('<H',opt,0,magic);struct.pack_into('<I',opt,16,0x1000)
    raw=bytearray(64);raw[:2]=b'MZ';struct.pack_into('<I',raw,60,64)
    return raw+b'PE\0\0'+struct.pack('<HHIIIHH',machine,1,0,0,0,len(opt),0)+opt+bytes(40)


def mach_fixture(platform=2, cpu=0x100000c):
    cmd=struct.pack('<6I',0x32,24,platform,0,0,0)
    return struct.pack('<8I',0xfeedfacf,cpu,0,2,1,len(cmd),0,0)+cmd


class Tools(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.root=pathlib.Path(self.tmp.name)
    def tearDown(self):self.tmp.cleanup()
    def put(self,name,content):
        p=self.root/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(content);return p
    def test_x86(self):self.assertEqual(audit.pe(self.put('x.exe',pe_fixture(0x14c,0x10b)))['architecture'],'x86')
    def test_x64(self):self.assertEqual(audit.pe(self.put('x.exe',pe_fixture(0x8664,0x20b)))['architecture'],'x64')
    def test_bad_pe(self):
        with self.assertRaises(ValueError):audit.pe(self.put('bad.exe',b'MZ'))
    def test_inconsistent_pe(self):
        with self.assertRaises(ValueError):audit.pe(self.put('bad.exe',pe_fixture(0x8664,0x10b)))
    def test_ios_macho(self):
        raw=mach_fixture();self.assertEqual(audit.macho(io.BytesIO(raw),len(raw))['platform'],'iOS device')
    def test_simulator(self):
        raw=mach_fixture(7)
        with self.assertRaises(ValueError):audit.macho(io.BytesIO(raw),len(raw))
    def test_nonarm(self):
        raw=mach_fixture(2,0x1000007)
        with self.assertRaises(ValueError):audit.macho(io.BytesIO(raw),len(raw))
    def test_ipa(self):
        p=self.root/'fixture.ipa'
        with zipfile.ZipFile(p,'w') as z:
            z.writestr('Payload/Test.app/Info.plist',plistlib.dumps({'CFBundleExecutable':'Test','CFBundleIdentifier':'org.example.test'}));z.writestr('Payload/Test.app/Test',mach_fixture())
        result=audit.ipa(p);self.assertFalse(result['signature_blob_present']);self.assertEqual(result['architecture'],'arm64')
    def test_manifest(self):
        self.put('textures/a.dat',b'abc');m=manifest.build(self.root,'test-game','1',['textures/a.dat']);self.assertEqual(manifest.verify(self.root,m),m)
    def test_changed_data(self):
        self.put('a.dat',b'a');m=manifest.build(self.root,'test','1',['a.dat']);self.put('a.dat',b'b')
        with self.assertRaises(ValueError):manifest.verify(self.root,m)
    def test_path_escape(self):
        with self.assertRaises(ValueError):manifest.build(self.root,'test','1',['../a.dat'])
    def test_executable(self):
        self.put('a.exe',b'abc')
        with self.assertRaises(ValueError):manifest.build(self.root,'test','1',['a.exe'])
    def test_disguised_exe(self):
        self.put('a.dat',b'MZabc')
        with self.assertRaises(ValueError):manifest.build(self.root,'test','1',['a.dat'])
    def test_symlink(self):
        p=self.put('a.dat',b'abc');(self.root/'link.dat').symlink_to(p)
        with self.assertRaises(ValueError):manifest.build(self.root,'test','1',['link.dat'])
    def test_case_duplicate(self):
        self.put('a.dat',b'a')
        with self.assertRaises(ValueError):manifest.build(self.root,'test','1',['a.dat','A.dat'])

if __name__=='__main__':unittest.main()
