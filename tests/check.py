from pathlib import Path
import subprocess,tempfile,yaml
def read(path):
    return yaml.safe_load(Path(path).read_text())
for f in Path('.').rglob('*.y*ml'):
    list(yaml.safe_load_all(f.read_text()))
inv=read('automation/inventory/hosts.yml')['all']['children']['pqc']['hosts']
macs=set()
for f in Path('gitops/vms').glob('pqc*.yaml'):
    vm=read(f)['spec']
    spec=vm['template']['spec']
    assert spec['volumes'][0]['dataVolume']['name']==vm['dataVolumeTemplates'][0]['metadata']['name']
    cloud=spec['volumes'][1]['cloudInitNoCloud']
    lan=yaml.safe_load(cloud['networkData'])['ethernets']['lan']
    mac=lan['match']['macaddress']
    assert mac not in macs and mac==spec['domain']['devices']['interfaces'][0]['macAddress']
    macs.add(mac)
    host=yaml.safe_load(cloud['userData'])['fqdn']
    if host in inv:
        assert inv[host]['ansible_host']==lan['addresses'][0].split('/')[0]
assert len(macs)==4
for play in ('onboard','assess'):
    subprocess.run(['ansible-playbook','-i','automation/inventory/hosts.yml','automation/'+play+'.yml','--syntax-check'],check=True)
tasks=read('automation/assess.yml')[0]['tasks'][2:4]
target=read('automation/settings.yml')['target_kex']
cases=[]
for rc,kex,result in [(0,target,'PASS'),(0,'curve25519-sha256','REVIEW'),(255,target,'UNKNOWN'),(0,'','UNKNOWN')]:
    data=dict(target_kex=target,ansible_facts=dict(distribution_version='9.7'),
              probe=dict(rc=rc,stderr='debug1: kex: algorithm: '+kex+'\n'),
              evidence=dict(results=[dict(stdout='DEFAULT',stdout_lines=[target],rc=0)]*4+[dict(stdout_lines=['kexalgorithms '+target])]))
    cases.append(dict(hosts='localhost',gather_facts=False,vars=data,tasks=tasks+[{'ansible.builtin.assert':{'that':"report.ssh_baseline == '"+result+"'"}}]))
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'test.yml'
    p.write_text(yaml.safe_dump(cases))
    subprocess.run(['ansible-playbook','-i','localhost,',str(p)],check=True)
