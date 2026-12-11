"""Isolated journal/date/ownership safety tests; these never contact the application."""
import importlib.util,json,tempfile,unittest,io,contextlib
from unittest.mock import patch
from pathlib import Path
spec=importlib.util.spec_from_file_location('seed',Path(__file__).with_name('seed_university_demo.py'));module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
class FakeAPI:
    base='http://127.0.0.1:18080'
    def __init__(self):self.posts=0;self.rows=[];self.fail=False
    def call(self,method,path,body=None,**kwargs):
        if method=='GET':return self.rows
        self.posts+=1
        if self.fail:raise RuntimeError('uncertain transport')
        value=dict(body,idPart=42);self.rows.append(value);return value
class SafetyTests(unittest.TestCase):
    def setUp(self):self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.path=Path(self.temp.name)/'manifest.json';self.api=FakeAPI();self.seed=module.Seed(self.api,self.path,'2026-12-11');self.seed.state=dict(gateway=self.api.base,specHash=module.digest(self.seed.spec),anchorDate='2026-12-11',baseline=dict(participants=[],resources=[]),records={})
    def test_cardinalities_roles_and_date_semantics(self):
        s=self.seed;self.assertEqual([len(s.events),len(s.spec['participants']),len(s.spec['resources'])],[12,36,18]);self.assertEqual(sum(len(v) for v in s.members),172);self.assertEqual(len({p for v in s.members for p in v}),36);self.assertEqual(sum(e['feedback'] for e in s.events),33);self.assertEqual(sum(e['update'] for e in s.events),6);self.assertEqual(sum(e['endOffset']<0 for e in s.events),6);self.assertEqual(sum(e['startOffset']<0<=e['endOffset'] for e in s.events),2);self.assertEqual(sum(e['startOffset']>=0 for e in s.events),4);self.assertTrue(all(len(e['final']['description'])<=255 for e in s.events))
    def test_feedback_is_registered_and_completed_only(self):
        self.assertTrue(all(e['feedback']<=len(self.seed.members[i]) and (not e['feedback'] or e['endOffset']<0) for i,e in enumerate(self.seed.events)))
    def test_resource_assignment_and_reservation_are_distinct(self):
        resources=self.seed.spec['resources'];self.assertEqual(sum(r['event'] is not None for r in resources),14);self.assertEqual(sum(r['reserve'] for r in resources),10);self.assertTrue(any(r['reserve'] and r['event'] is None for r in resources));self.assertTrue(any(not r['reserve'] and r['event'] is not None for r in resources))
    def test_completed_create_is_reused_without_post(self):
        body=dict(nom='Fictional',prenom='Student',tache='INVITE');first=self.seed.create('person','/api/v1/participants',body,'idPart','/api/v1/participants');second=self.seed.create('person','/api/v1/participants',body,'idPart','/api/v1/participants');self.assertEqual(first,second);self.assertEqual(self.api.posts,1)
    def test_uncertain_write_is_journalled_and_never_blindly_retried(self):
        self.api.fail=True;body=dict(nom='Fictional',prenom='Student',tache='INVITE')
        with self.assertRaises(RuntimeError):self.seed.create('person','/api/v1/participants',body,'idPart','/api/v1/participants')
        self.assertEqual(json.loads(self.path.read_text())['records']['person']['phase'],'SUBMITTING')
        with self.assertRaises(RuntimeError):self.seed.create('person','/api/v1/participants',body,'idPart','/api/v1/participants')
        self.assertEqual(self.api.posts,1)
    def test_unknown_success_is_reconciled_only_by_unique_new_identity(self):
        body=dict(nom='Fictional',prenom='Student',tache='INVITE');self.seed.records['person']=dict(phase='SUBMITTING');self.api.rows=[dict(body,idPart=42)]
        self.assertEqual(self.seed.create('person','/api/v1/participants',body,'idPart','/api/v1/participants')['idPart'],42);self.assertEqual(self.api.posts,0)
    def test_uncertain_registration_is_reconciled_without_reposting(self):
        self.seed.records['link']=dict(phase='SUBMITTING')
        with self.assertRaises(RuntimeError):self.seed.link('link','/api/v1/events/1/participants/42',False)
        self.seed.link('link','/api/v1/events/1/participants/42',True)
        self.assertEqual(self.api.posts,0);self.assertEqual(self.seed.records['link']['phase'],'CONFIRMED')
    def test_preview_uses_frozen_manifest_date_without_credentials_or_api(self):
        self.seed.state['anchorDate']='2001-01-10';self.seed.persist();output=io.StringIO()
        with patch('sys.argv',['seed','--gateway',self.api.base,'--manifest',str(self.path),'--plan-only']),patch.dict('os.environ',{},clear=True),contextlib.redirect_stdout(output):module.main()
        result=json.loads(output.getvalue());self.assertEqual(result['anchorDate'],'2001-01-10');self.assertFalse(result['writes'])
    def test_anchor_is_frozen_and_gateway_changes_are_rejected(self):
        self.seed.persist();again=module.Seed(self.api,self.path);self.assertEqual(str(again.anchor),'2026-12-11')
        with self.assertRaises(ValueError):module.Seed(self.api,self.path,'2026-12-12')
        self.api.base='http://127.0.0.1:9999'
        with self.assertRaises(ValueError):module.Seed(self.api,self.path)
if __name__=='__main__':unittest.main()
