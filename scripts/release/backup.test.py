import importlib.util
import io
import tarfile
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('backup', Path(__file__).with_name('backup.py'))
backup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(backup)


class ExtractionSafetyTests(unittest.TestCase):
    def test_existing_destination_is_untouched(self):
        with tempfile.TemporaryDirectory() as temporary:
            target = Path(temporary)
            marker = target / 'keep'
            marker.write_bytes(b'original')
            args = SimpleNamespace(snapshot='a' * 64, destination=target)
            with patch.object(backup, 'restic') as restic:
                with self.assertRaisesRegex(RuntimeError, 'fresh destination'):
                    backup.extract(args, target / 'repository', target / 'password')
                restic.assert_not_called()
            self.assertEqual(marker.read_bytes(), b'original')

    def test_archive_cannot_create_paths_or_links_outside_bundle(self):
        for unsafe in ('parent-path', 'symlink'):
            with self.subTest(unsafe=unsafe), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                target = root / 'restore'
                args = SimpleNamespace(snapshot='a' * 64, destination=target)

                def restore_archive(*args, **kwargs):
                    names = ['deploy.env', 'postgres.dump', 'objects.tar', 'manifest.json']
                    names += ['runtime/' + name for name in backup.SECRETS]
                    with tarfile.open(target / 'bundle.tar', 'w') as archive:
                        for name in names:
                            member = tarfile.TarInfo(name)
                            if name == 'runtime/api.json':
                                if unsafe == 'parent-path':
                                    member.name = '../escaped'
                                else:
                                    member.type = tarfile.SYMTYPE
                                    member.linkname = '../../escaped'
                            member.size = 0
                            archive.addfile(member, io.BytesIO())

                with patch.object(backup, 'restic', side_effect=restore_archive):
                    with self.assertRaisesRegex(RuntimeError, 'Unexpected archive contents'):
                        backup.extract(args, root / 'repository', root / 'password')
                self.assertFalse((root / 'escaped').exists())
                self.assertFalse((target / 'escaped').exists())
                self.assertEqual(list((target / 'bundle/runtime').iterdir()), [])


if __name__ == '__main__':
    unittest.main()
