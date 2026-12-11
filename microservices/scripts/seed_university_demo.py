"""API-only, journalled university demo seed. Credentials are inherited privately, never persisted."""
import argparse, base64, collections, datetime as dt, hashlib, http.cookiejar, json, os, random, sys, time
from decimal import Decimal
from pathlib import Path
from urllib.request import Request, build_opener, HTTPCookieProcessor
from urllib.error import HTTPError
from urllib.parse import urlparse

SPEC = Path(__file__).resolve().parents[1] / 'demo-data/university.json'
def digest(value): return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(',', ':')).encode()).hexdigest()
def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary=path.with_suffix('.tmp');temporary.write_text(json.dumps(value, indent=2)+'\n');os.replace(temporary,path)
def money(resources): return sum((Decimal(str(r['prixUnit']))*r['quantite'] for r in resources if r['reserve'] and not r.get('archived',False)),Decimal(0))
def same(value, expected): return all(value.get(k)==v for k,v in expected.items())
class API:
    def __init__(self, base):
        parsed=urlparse(base)
        if parsed.scheme!='http' or parsed.hostname not in ('localhost','127.0.0.1') or parsed.path: raise ValueError('Use the actual loopback API Gateway URL')
        self.base=base.rstrip('/');self.opener=build_opener(HTTPCookieProcessor(http.cookiejar.CookieJar()))
        self.auth='Basic '+base64.b64encode((os.environ['GATEWAY_USERNAME']+':'+os.environ['GATEWAY_PASSWORD']).encode()).decode()
        self.last=0;self.writes=0;self.ledger=[]
    def call(self, method, path, body=None, allow=()):
        if not path.startswith(('/api/v1/','/logistics','/client/','/auth/session','/lab/')): raise ValueError('Unsupported API path')
        headers={'Authorization':self.auth,'Accept':'application/json'}
        if method!='GET':headers['X-XSRF-TOKEN']=self.call('GET','/auth/session')['csrfToken']
        data=None if body is None else json.dumps(body).encode()
        if data is not None:headers['Content-Type']='application/json'
        for attempt in range(4 if method=='GET' else 1):
            time.sleep(max(0,.28-(time.monotonic()-self.last)));self.last=time.monotonic()
            started=time.monotonic();code=0
            try:
                with self.opener.open(Request(self.base+path,data=data,headers=headers,method=method),timeout=30) as response:code=response.status;raw=response.read()
            except HTTPError as error:
                code=error.code;raw=error.read()
                self.ledger.append(dict(method=method,path=path,status=code,durationMs=round((time.monotonic()-started)*1000)))
                if code in allow:return None
                if method=='GET' and code in (429,502,503,504) and attempt<3:time.sleep(1.3);continue
                raise RuntimeError(f'{method} {path}: HTTP {code}; uncertain writes are never resubmitted') from None
            except Exception:
                raise RuntimeError(f'{method} {path}: transport failure; inspect the journal before repeating a write') from None
            self.ledger.append(dict(method=method,path=path,status=code,durationMs=round((time.monotonic()-started)*1000)))
            if method!='GET':self.writes+=1
            return json.loads(raw) if raw else None

class Seed:
    def __init__(self, api, manifest, anchor=None):
        self.api=api;self.path=manifest;self.spec=json.loads(SPEC.read_text());self.records={}
        self.state=json.loads(manifest.read_text()) if manifest.exists() else None
        if self.state:
            if self.state['gateway']!=api.base or self.state['specHash']!=digest(self.spec):raise ValueError('Manifest Gateway/spec changed; refusing a duplicate or destructive seed')
            if anchor and anchor!=self.state['anchorDate']:raise ValueError('Dates are frozen by the manifest; rerun without changing the anchor')
            self.records=self.state['records'];self.anchor=dt.date.fromisoformat(self.state['anchorDate'])
        else:self.anchor=dt.date.fromisoformat(anchor) if anchor else (dt.datetime.now(dt.timezone.utc)+dt.timedelta(hours=1)).date()
        self.events=[];self.people=[];self.resources=[]
        for event in self.spec['events']:
            final=dict(description=event['description'],dateDebut=str(self.anchor+dt.timedelta(days=event['startOffset'])),dateFin=str(self.anchor+dt.timedelta(days=event['endOffset'])),cout=event['budget'])
            initial=dict(final)
            if event['update']:initial.update(description=event['title']+' - initial programme [FST demonstration]',cout=event['budget']-300)
            self.events.append(dict(event,initial=initial,final=final))
        self.members=[]
        for i,event in enumerate(self.events):
            fixed=[20+i%8,28+i%6,34+i%2];others=[n for n in range(36) if n not in fixed];random.Random(20261210+i).shuffle(others)
            self.members.append((fixed+others)[:event['registrations']])
        assert len(set(n for members in self.members for n in members))==36
    def persist(self):self.state['records']=self.records;save(self.path,self.state)
    def snapshot(self):
        a=self.api;events=a.call('GET','/api/v1/events');snapshots=a.call('GET','/api/v1/events/snapshots')
        return dict(events=events,snapshots=snapshots,participants=a.call('GET','/api/v1/participants?includeArchived=true'),resources=a.call('GET','/logistics'))
    def baseline(self):
        base=self.snapshot();base['eventEvidence']={}
        for event in base['events']:
            i=event['idEvent'];base['eventEvidence'][str(i)]=dict(history=self.api.call('GET',f'/api/v1/events/cqrs/queries/{i}/history',allow=(404,)),feedback=self.api.call('GET',f'/api/v1/feedback/event/{i}'))
        return base
    def initialise(self):
        health=self.api.call('GET','/api/v1/events/cqrs/status')
        if not health['axonConnected'] or not health['projectionRunning'] or health['projectionError']:raise RuntimeError('Real Axon/projection readiness is required')
        if self.state:return
        baseline=self.baseline()
        # Never silently adopt or duplicate a pre-existing display identity if the manifest is lost.
        planned_names={(p['nom'],p['prenom']) for p in self.spec['participants']}
        if any((p['nom'],p['prenom']) in planned_names for p in baseline['participants']):raise RuntimeError('A planned fictional name already exists; locate the original demo manifest before proceeding')
        if any('[FST demonstration]' in e['description'] for e in baseline['events']) or any(r['description'].startswith('FST Demo | ') for r in baseline['resources']):raise RuntimeError('Dataset identities already exist without this manifest; recover the manifest, never create duplicates')
        self.state=dict(version=self.spec['version'],gateway=self.api.base,anchorDate=str(self.anchor),specHash=digest(self.spec),baseline=baseline,records={})
        self.persist()
    def create(self,key,path,body,id_field,list_path):
        record=self.records.get(key)
        if record and record['phase']=='CONFIRMED':return record['value']
        if record:
            baseline_ids={p[id_field] for p in self.state['baseline']['participants' if id_field=='idPart' else 'resources']}
            matches=[v for v in self.api.call('GET',list_path) if same(v,body) and v[id_field] not in baseline_ids]
            if len(matches)!=1:raise RuntimeError(f'Uncertain {key}: reconcile its API result; no second create attempted')
            value=matches[0]
        else:
            self.records[key]=dict(phase='SUBMITTING',request=body);self.persist()
            value=self.api.call('POST',path,body)
        self.records[key]=dict(phase='CONFIRMED',value=value);self.persist();return value
    def projected(self,id,expected):
        deadline=time.monotonic()+60
        while time.monotonic()<deadline:
            value=self.api.call('GET',f'/api/v1/events/cqrs/queries/{id}')
            if same(value,expected):return value
            time.sleep(.5)
        raise RuntimeError(f'Projection for Event {id} pending; command was not resubmitted')
    def event(self,event):
        key=event['key'];record=self.records.get(key)
        if not record:
            self.records[key]=dict(phase='SUBMITTING',request=event['initial']);self.persist()
            accepted=self.api.call('POST','/api/v1/events/cqrs/commands',event['initial'])
            self.records[key]=dict(phase='CONFIRMED',value=accepted);self.persist()
        elif record['phase']!='CONFIRMED':
            matches=[v for v in self.api.call('GET','/api/v1/events') if same(v,event['initial'])]
            if len(matches)!=1:raise RuntimeError('Uncertain Event create; reconcile projected identity before continuing')
            id=matches[0]['idEvent'];history=self.api.call('GET',f'/api/v1/events/cqrs/queries/{id}/history')
            if not history or not same(history[0]['payload'],event['initial']):raise RuntimeError('Cannot prove the uncertain Event create belongs to this journal')
            self.records[key]=dict(phase='CONFIRMED',value=dict(idEvent=id,aggregateId=history[0]['payload']['aggregateId']));self.persist()
        id=self.records[key]['value']['idEvent'];history=self.api.call('GET',f'/api/v1/events/cqrs/queries/{id}/history')
        if not history or not same(history[0]['payload'],event['initial']):raise RuntimeError('Tracked Event identity/history changed; no overwrite performed')
        update_record=self.records.get(key+'-update')
        if not update_record or update_record['phase']!='SUBMITTING':
            self.projected(id,event['final'] if update_record else event['initial'])
        if event['update']:
            update_key=key+'-update';latest=self.api.call('GET',f'/api/v1/events/cqrs/queries/{id}/history')
            if same(latest[-1]['payload'],event['final']):
                self.records[update_key]=dict(phase='CONFIRMED',value=dict(idEvent=id));self.persist()
            elif update_key in self.records:raise RuntimeError('Uncertain update not observed in history; never resubmit automatically')
            else:
                if not same(latest[-1]['payload'],event['initial']):raise RuntimeError('Tracked Event was edited outside seeding; no overwrite')
                self.records[update_key]=dict(phase='SUBMITTING',request=event['final']);self.persist()
                self.api.call('PUT',f'/api/v1/events/cqrs/commands/{id}',event['final'])
                self.records[update_key]=dict(phase='CONFIRMED',value=dict(idEvent=id));self.persist()
        self.projected(id,event['final']);return id
    def link(self,key,path,present):
        if present:self.records[key]=dict(phase='CONFIRMED');self.persist();return
        if key in self.records:raise RuntimeError(f'Tracked association {key} missing or uncertain; refusing to repair changed data silently')
        self.records[key]=dict(phase='SUBMITTING');self.persist();self.api.call('POST',path)
        self.records[key]=dict(phase='CONFIRMED');self.persist()
    def run(self):
        self.initialise()
        for event in self.events:print('CQRS:',event['title'],flush=True);self.event(event)
        for person in self.spec['participants']:self.create(person['key'],'/api/v1/participants',{k:person[k] for k in ('nom','prenom','tache')},'idPart','/api/v1/participants')
        for resource in self.spec['resources']:self.create(resource['key'],'/logistics',{k:resource[k] for k in ('description','reserve','prixUnit','quantite')},'idLog','/logistics')
        for i,event in enumerate(self.events):
            id=self.records[event['key']]['value']['idEvent'];registered=self.api.call('GET',f'/api/v1/events/{id}/participants?size=100');ids={p['idPart'] for p in registered}
            for n in self.members[i]:
                person=self.records[self.spec['participants'][n]['key']]['value']['idPart'];self.link(f'reg-{i}-{n}',f'/api/v1/events/{id}/participants/{person}',person in ids)
            print('Registrations:',event['title'],len(self.members[i]),flush=True)
        snapshots=self.api.call('GET','/api/v1/events/snapshots');owners={r:s['event']['idEvent'] for s in snapshots for r in s['logisticsIds']}
        for resource in self.spec['resources']:
            if resource['event'] is None:continue
            id=self.records[self.events[resource['event']]['key']]['value']['idEvent'];resource_id=self.records[resource['key']]['value']['idLog']
            if resource_id in owners and owners[resource_id]!=id:raise RuntimeError('A tracked resource is owned by another Event; no reassignment')
            self.link('assign-'+resource['key'],f'/api/v1/events/{id}/logistics/{resource_id}',owners.get(resource_id)==id)
        for i,event in enumerate(self.events):
            if not event['feedback']:continue
            id=self.records[event['key']]['value']['idEvent'];existing=self.api.call('GET',f'/api/v1/feedback/event/{id}')
            for j,n in enumerate(self.members[i][:event['feedback']]):
                person=self.records[self.spec['participants'][n]['key']]['value']['idPart'];key=f'feedback-{i}-{n}'
                body=dict(eventId=id,participantId=person,note=[4,5,3,4,2,5,4,3][(i+j)%8],commentaire=event['title']+': '+self.spec['comments'][(i+j)%8])
                matches=[f for f in existing if f['participantId']==person]
                if matches:
                    if not same(matches[0],body):raise RuntimeError('Tracked Feedback differs; no overwrite')
                    self.records[key]=dict(phase='CONFIRMED',value=matches[0]);self.persist()
                elif key in self.records:raise RuntimeError('Uncertain or changed Feedback; no duplicate submit')
                else:
                    self.records[key]=dict(phase='SUBMITTING',request=body);self.persist();value=self.api.call('POST','/api/v1/feedback',body)
                    self.records[key]=dict(phase='CONFIRMED',value=value);self.persist()
        return self.verify()
    def verify(self):
        if not self.state:raise ValueError('No existing tracked dataset to verify')
        a=self.api;now=self.snapshot();checks=[]
        def check(name,condition):
            if not condition:raise AssertionError(name)
            checks.append(dict(name=name,passed=True))
        def mapping(rows,key):return {r[key]:r for r in rows}
        for name,key in [('events','idEvent'),('participants','idPart'),('resources','idLog')]:
            current=mapping(now[name],key)
            for old in self.state['baseline'][name]:check('Preserved original '+name+' #'+str(old[key]),digest(current.get(old[key]))==digest(old))
        current_snap={s['event']['idEvent']:s for s in now['snapshots']}
        for old in self.state['baseline']['snapshots']:check('Preserved original associations #'+str(old['event']['idEvent']),digest(current_snap[old['event']['idEvent']])==digest(old))
        for id,evidence in self.state['baseline']['eventEvidence'].items():
            check('Preserved original Axon history #'+id,digest(a.call('GET',f'/api/v1/events/cqrs/queries/{id}/history',allow=(404,)))==digest(evidence['history']))
            check('Preserved original Feedback #'+id,digest(a.call('GET',f'/api/v1/feedback/event/{id}'))==digest(evidence['feedback']))
        people={self.records[p['key']]['value']['idPart']:p for p in self.spec['participants']};resources={self.records[r['key']]['value']['idLog']:r for r in self.spec['resources']}
        all_people=mapping(now['participants'],'idPart');all_resources=mapping(now['resources'],'idLog')
        for id,p in people.items():check('Fictional participant active and correct #'+str(id),same(all_people[id],{k:p[k] for k in ('nom','prenom','tache')}) and all_people[id].get('active',False))
        for id,r in resources.items():check('Active resource correct #'+str(id),same(all_resources[id],{k:r[k] for k in ('description','reserve','prixUnit','quantite')}) and not all_resources[id].get('archived',False))
        stats=a.call('GET','/api/v1/event-stats');by_stat=mapping(stats,'idEvent');summaries=[];all_feedback_count=0
        for i,event in enumerate(self.events):
            id=self.records[event['key']]['value']['idEvent'];value=self.projected(id,event['final']);history=a.call('GET',f'/api/v1/events/cqrs/queries/{id}/history')
            check('CQRS sequence and history #'+str(id),len(history)==(2 if event['update'] else 1) and [h['sequence'] for h in history]==list(range(len(history))) and same(history[-1]['payload'],event['final']))
            pids={self.records[self.spec['participants'][n]['key']]['value']['idPart'] for n in self.members[i]};snapshot=current_snap[id]
            check('Exact registrations #'+str(id),set(snapshot['participantIds'])==pids)
            assigned={r_id:r for r_id,r in resources.items() if r['event']==i};check('Exclusive resource assignments #'+str(id),set(snapshot['logisticsIds'])==set(assigned))
            feedback=a.call('GET',f'/api/v1/feedback/event/{id}');check('Feedback eligibility/count #'+str(id),len(feedback)==event['feedback'] and all(f['participantId'] in pids and type(f['note']) is int and 1<=f['note']<=5 for f in feedback) and (not feedback or event['endOffset']<0))
            expected_feedback=[]
            for j,n in enumerate(self.members[i][:event['feedback']]):
                person=self.records[self.spec['participants'][n]['key']]['value']['idPart'];expected_feedback.append((person,[4,5,3,4,2,5,4,3][(i+j)%8],event['title']+': '+self.spec['comments'][(i+j)%8]))
            check('Exact ratings and meaningful comments #'+str(id),sorted((f['participantId'],f['note'],f['commentaire']) for f in feedback)==sorted(expected_feedback))
            cost=money(assigned.values());rating=sum(f['note'] for f in feedback)/len(feedback) if feedback else 0;s=by_stat[id];roles=dict(collections.Counter(all_people[p]['tache'] for p in pids))
            check('Event-specific composed statistics #'+str(id),s['nbParticipants']==len(pids) and s['nbLogistics']==len(assigned) and s['nbLogisticsReservees']==sum(r['reserve'] for r in assigned.values()) and Decimal(str(s['coutLogistiqueReservee']))==cost and s['nbFeedbacks']==len(feedback) and abs(s['averageRating']-rating)<1e-8 and all(s['participantsParTache'][role]==roles.get(role,0) for role in s['participantsParTache']))
            actual_cost=a.call('GET',f'/api/v1/events/{id}/logistics/cost');check('Owning Event cost matches Statistics #'+str(id),Decimal(str(actual_cost['coutLogistiqueReservee']))==cost)
            summaries.append(dict(idEvent=id,title=event['title'],description=value['description'],dateDebut=value['dateDebut'],dateFin=value['dateFin'],budget=value['cout'],registrations=len(pids),assignedResources=len(assigned),reservedCost=float(cost),feedbackCount=len(feedback),averageRating=rating,historyEntries=len(history)))
        owners=[r for s in now['snapshots'] for r in s['logisticsIds']];check('One Event maximum per resource',len(owners)==len(set(owners)))
        global_stats=a.call('GET','/api/v1/event-stats/summary');active_people=[p for p in now['participants'] if p.get('active',False)];roles=collections.Counter(p['tache'] for p in active_people)
        today=(dt.datetime.now(dt.timezone.utc)+dt.timedelta(hours=1)).date();upcoming=sum(dt.date.fromisoformat(e['dateDebut'])>=today for e in now['events']);reserved=sum(r['reserve'] for r in now['resources']);rate=100*reserved/len(now['resources'])
        check('Global counts and Tunis upcoming semantics',global_stats['nbEvents']==len(now['events']) and global_stats['nbEventsAVenir']==upcoming and global_stats['nbParticipants']==len(active_people) and global_stats['nbLogistics']==len(now['resources']))
        check('Global roles, reservation rate and actual reserved cost',all(global_stats['participantsParTache'][role]==roles.get(role,0) for role in global_stats['participantsParTache']) and global_stats['nbLogisticsReservees']==reserved and abs(global_stats['tauxReservation']-rate)<1e-8 and Decimal(str(global_stats['coutTotalLogistiqueReservee']))==money(now['resources']))
        check('Global Feedback count reconciles all Events',global_stats['nbFeedbacks']==sum(s['nbFeedbacks'] for s in stats))
        total_reviews=sum(s['nbFeedbacks'] for s in stats);rating=sum(s['nbFeedbacks']*s['averageRating'] for s in stats)/total_reviews if total_reviews else None
        check('Active resources available for Architecture Lab',len(resources)==18 and all(r['quantite']>0 and r['prixUnit']>=0 for r in resources.values()))
        lab=a.call('GET','/lab/status',allow=(404,));check('Actual application nodes healthy',lab is None or all(n['health']=='UP' for n in lab['nodes']))
        signature=digest(dict(snapshot=now,histories={s['idEvent']:a.call('GET',f"/api/v1/events/cqrs/queries/{s['idEvent']}/history") for s in summaries},statistics=stats,summary=global_stats))
        result=dict(source='FRESH_LIVE',verifiedUtc=dt.datetime.now(dt.timezone.utc).isoformat(),anchorDate=str(self.anchor),version=self.spec['version'],counts=dict(events=12,participants=36,resources=18,registrations=sum(len(m) for m in self.members),feedback=sum(e['feedback'] for e in self.events),cqrsUpdates=sum(e['update'] for e in self.events),assignedResources=14,unassignedResources=4,reservedResources=sum(r['reserve'] for r in resources.values())),datasetEvents=summaries,globalStatistics=global_stats,weightedAverageRating=rating,datasetRoleDistribution=dict(collections.Counter(p['tache'] for p in people.values())),originalRecordHashesPreserved=True,checks=checks,signature=signature,businessWritesThisRun=self.api.writes,requestLedger=self.api.ledger,healthyNodes=0 if lab is None else sum(n['health']=='UP' for n in lab['nodes']),activeResourceIds=list(resources),participantIds=list(people),passed=True)
        save(self.path.parent/'verification.json',result);print(json.dumps({k:result[k] for k in ('counts','globalStatistics','weightedAverageRating','businessWritesThisRun','healthyNodes','passed')},indent=2),flush=True);return result

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--gateway',required=True);parser.add_argument('--manifest',type=Path,required=True);parser.add_argument('--anchor');parser.add_argument('--verify-only',action='store_true');parser.add_argument('--plan-only',action='store_true');args=parser.parse_args()
    spec=json.loads(SPEC.read_text());anchor=args.anchor or str((dt.datetime.now(dt.timezone.utc)+dt.timedelta(hours=1)).date())
    if args.plan_only:
        if args.manifest.exists():
            stored=json.loads(args.manifest.read_text())
            if args.anchor and args.anchor!=stored['anchorDate']:raise ValueError('Preview preserves the manifest anchor; do not shift an existing dataset')
            anchor=stored['anchorDate']
        print(json.dumps(dict(dataset=spec['version'],anchorDate=anchor,events=len(spec['events']),participants=len(spec['participants']),resources=len(spec['resources']),registrations=sum(e['registrations'] for e in spec['events']),feedback=sum(e['feedback'] for e in spec['events']),writes=False),indent=2));return
    api=API(args.gateway);seed=Seed(api,args.manifest,args.anchor)
    if args.verify_only:seed.verify()
    else:seed.run()
if __name__=='__main__':
    try:main()
    except Exception as error:print('SEED STOPPED: '+str(error),file=sys.stderr);sys.exit(1)
