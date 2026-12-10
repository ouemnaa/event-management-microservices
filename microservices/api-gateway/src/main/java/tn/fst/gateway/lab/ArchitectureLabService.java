package tn.fst.gateway.lab;

import jakarta.annotation.PreDestroy;
import java.io.IOException;
import java.net.*;
import java.net.http.*;
import java.nio.file.*;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicReference;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/** Local demonstration control plane: no caller-supplied commands, URLs, PIDs or paths. */
@Service @Profile("architecture-lab")
@ConditionalOnProperty(name="architecture-lab.enabled",havingValue="true")
public class ArchitectureLabService {
 public record Scenario(String id,String title,String concept,String expected,boolean disruptive){}
 public static final List<Scenario> SCENARIOS=List.of(
  new Scenario("discovery","Eureka discovery","Registry and live process health","All business instances registered UP",false),
  new Scenario("gateway","Gateway security and routing","Central authentication boundary","401 without credentials; 200 authenticated",false),
  new Scenario("feign","OpenFeign communication","Synchronous service-to-service REST","Facade returns a real resource through discovery",false),
  new Scenario("balance","Logistics load balancing","Spring Cloud LoadBalancer","Requests reach both real Logistics ports",false),
  new Scenario("retry","Retry and network failure","Three physical attempts and bounded backoff","503, exactly three attempts, at least two 500 ms delays",true),
  new Scenario("rate-limit","Rate limiter","Five logical requests per second","Both successful responses and HTTP 429",true),
  new Scenario("circuit","Circuit breaker and fallback","OPEN → HALF_OPEN → CLOSED","Open circuit rejects without physical attempts, then recovers",true),
  new Scenario("unavailable","Unavailable Logistics services","Failure isolation and automatic restart","Explicit 503 fallback and supervisor recovery",true),
  new Scenario("latency","Dependency latency > 5 seconds","Read timeout with retry","504 across three physical attempts; at least 15 seconds",true),
  new Scenario("incorrect","Incorrect dependency response","Response validation","502 with one attempt; no retry of invalid data",true),
  new Scenario("database","External MySQL connection outage","Hikari recovery without database restart","Real Logistics datasource returns 503, then reconnects",true),
  new Scenario("recovery","Automatic Events recovery","Owned-process supervision","Replacement PID, Eureka readiness and preserved histories",true),
  new Scenario("cqrs","CQRS commands and projection","Axon event sourcing and eventual consistency","Accepted create/update, actual history and matching projection",true),
  new Scenario("tracing","Distributed tracing","W3C trace propagation through real services","One trace includes Gateway and downstream services in Zipkin",false),
  new Scenario("five-failures","Complete five-failure suite","Secured end-to-end resilience acceptance","All five faults asserted, cleanup and health verified",true));
 private final Path repository,stateFile,runs;
 private final HttpClient http=HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).connectTimeout(Duration.ofSeconds(1)).build();
 private final JsonMapper json=JsonMapper.builder().build();
 private final AtomicReference<Process> active=new AtomicReference<>();
 private final ExecutorService workers=Executors.newSingleThreadExecutor(r->{Thread t=new Thread(r,"architecture-lab-runner");t.setDaemon(true);return t;});
 public ArchitectureLabService(@Value("${architecture-lab.repository:${user.dir}}") String repository,
   @Value("${architecture-lab.state-file:target/application-state.json}") String stateFile,
   @Value("${server.address:127.0.0.1}") String bind) throws IOException {
  if(!InetAddress.getByName(bind).isLoopbackAddress())throw new IllegalStateException("Architecture Lab requires loopback binding");
  this.repository=Path.of(repository).toAbsolutePath().normalize();
  this.stateFile=this.repository.resolve(stateFile).normalize();
  this.runs=this.repository.resolve(".application/lab/runs");Files.createDirectories(runs);
 }
 private JsonNode readJson(Path path) throws IOException {
  // ReplaceFile can briefly hide a Windows directory entry. Retry reads only, never commands.
  for(int attempt=0;;attempt++){
   try{return json.readTree(Files.readAllBytes(path));}
   catch(IOException e){if(attempt>=7)throw e;try{Thread.sleep(25);}catch(InterruptedException interrupted){Thread.currentThread().interrupt();throw new IOException("Report read interrupted",interrupted);}}
  }
 }
 private JsonNode state() throws IOException {return readJson(stateFile);}
 String get(String url){
  try{var response=http.send(HttpRequest.newBuilder(URI.create(url)).timeout(Duration.ofSeconds(2)).header("Accept",url.contains("/eureka/")?"application/json":"*/*").GET().build(),HttpResponse.BodyHandlers.ofString());return response.statusCode()==200?response.body():"{}";}
  catch(InterruptedException e){Thread.currentThread().interrupt();return "{}";}catch(IOException|IllegalArgumentException e){return "{}";}
 }
 private String health(String url){try{JsonNode value=json.readTree(get(url));return value.path("database").asString("").equals("ok")?"UP":value.path("status").asString("UNKNOWN");}catch(RuntimeException e){return "UNKNOWN";}}
 public Map<String,Object> snapshot() throws IOException {
  JsonNode saved=state();List<Map<String,Object>> nodes=new ArrayList<>();
  if(!saved.path("settings").path("ArchitectureLab").asBoolean(false))throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Launcher demonstration mode is not enabled");
  JsonNode registry;try{registry=json.readTree(get("http://127.0.0.1:8761/eureka/apps"));}catch(RuntimeException e){registry=json.createObjectNode();}
  for(JsonNode entry:saved.path("processes")){
   String name=entry.path("name").asString(),url=entry.path("url").asString();
   if(!url.startsWith("http://127.0.0.1:"))continue;
   String application=name.equals("logistics-replica")?"logistics-service":name;
   boolean registered=false;int port=URI.create(url).getPort();
   JsonNode applications=registry.path("applications").path("application");
   for(JsonNode app:applications){if(!app.path("name").asString("").equalsIgnoreCase(application))continue;for(JsonNode instance:app.path("instance")){if(instance.path("status").asString("").equals("UP")&&instance.path("port").path("$").asInt()==port)registered=true;}}
   String status=name.equals("lab-database-proxy")?health("http://127.0.0.1:"+saved.path("settings").path("LogisticsPort").asInt()+"/actuator/health/db"):(name.equals("angular")?(get(url).contains("<app-root")?"UP":"UNKNOWN"):health(url+"/actuator/health"));
   Map<String,Object> node=new LinkedHashMap<>();node.put("id",name);node.put("url",url);node.put("health",status);node.put("registered",registered);node.put("port",port);node.put("recovery",entry.path("recoveryState").asString("UNVERIFIED"));node.put("restartAttempts",entry.path("recoveryAttempts").asInt());nodes.add(node);
  }
  for(String[] pair:List.of(new String[]{"events-service","events_db"},new String[]{"participant-service","participants_db"},new String[]{"logistics-service","logistics_db"},new String[]{"feedback-service","feedback_db"})){
   String owner=pair[0];String url=nodes.stream().filter(n->n.get("id").equals(owner)).map(n->n.get("url").toString()).findFirst().orElse("");
   nodes.add(Map.of("id",pair[1],"health",url.isEmpty()?"UNKNOWN":health(url+"/actuator/health/db"),"owner",owner,"source","Actual datasource health endpoint"));
  }
  JsonNode storage=readJson(Path.of(saved.path("storageFile").asString()));
  int axonPort=storage.path("axon").path("httpPort").asInt(8024);
  Map<String,String> links=Map.of("Eureka","http://127.0.0.1:8761","Swagger",saved.path("gateway").asString()+"/swagger-ui/index.html","Axon","http://127.0.0.1:"+axonPort,"Prometheus","http://127.0.0.1:19090","Grafana","http://127.0.0.1:13000","Zipkin","http://127.0.0.1:19411","SonarQube","http://127.0.0.1:19000/dashboard?id=event-management-microservices");
  for(String[] item:List.of(new String[]{"axon-server",links.get("Axon")+"/actuator/health"},new String[]{"grafana",links.get("Grafana")+"/api/health"},new String[]{"zipkin",links.get("Zipkin")+"/health"}))nodes.add(Map.of("id",item[0],"health",health(item[1]),"source","Actual infrastructure health response"));
  String prometheus="UNKNOWN";try{JsonNode targets=json.readTree(get(links.get("Prometheus")+"/api/v1/targets"));if(targets.path("status").asString("").equals("success")){boolean up=true;int count=0;for(JsonNode target:targets.path("data").path("activeTargets")){count++;if(!target.path("health").asString("").equals("up"))up=false;}prometheus=count>0?(up?"UP":"DEGRADED"):"EMPTY";}}catch(RuntimeException ignored){/* UNKNOWN is retained. */}
  nodes.add(Map.of("id","prometheus","health",prometheus,"source","Actual scrape target health"));
  return Map.of("observedAt",java.time.Instant.now().toString(),"mode","LOCAL_DEMONSTRATION","enabled",saved.path("settings").path("ArchitectureLab").asBoolean(false),"nodes",nodes,"links",links,"recovery",Map.of("enabled",saved.path("recovery").path("enabled").asBoolean(),"heartbeat",saved.path("recovery").path("heartbeatUtc").asString("UNKNOWN")),"scenarios",SCENARIOS);
 }
 private Path runPath(String id){try{UUID.fromString(id);}catch(IllegalArgumentException e){throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Invalid execution identifier");}return runs.resolve(id+".json");}
 public synchronized Map<String,String> start(String scenario,boolean confirmed) throws IOException {
  Scenario selected=SCENARIOS.stream().filter(s->s.id().equals(scenario)).findFirst().orElseThrow(()->new ResponseStatusException(HttpStatus.BAD_REQUEST,"Unsupported scenario"));
  if(selected.disruptive()&&!confirmed)throw new ResponseStatusException(HttpStatus.CONFLICT,"Explicit disruption confirmation required");
  if(!state().path("settings").path("ArchitectureLab").asBoolean(false))throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Launcher demonstration mode is not enabled");
  if(Files.exists(Path.of(state().path("run").asString()).resolve("lab-stop-requested")))throw new ResponseStatusException(HttpStatus.CONFLICT,"Official Stop is pending; new scenarios are disabled");
  Process existing=active.get();if(existing!=null&&existing.isAlive())throw new ResponseStatusException(HttpStatus.CONFLICT,"Another scenario is running");
  String id=UUID.randomUUID().toString();Path result=runPath(id);
  Files.writeString(result,json.writeValueAsString(Map.of("id",id,"scenario",scenario,"status","QUEUED","source","FRESH_LIVE","requests",List.of(),"assertions",List.of())));
  Process process=new ProcessBuilder("powershell.exe","-NoProfile","-ExecutionPolicy","Bypass","-File",repository.resolve("microservices/scripts/Invoke-ArchitectureScenario.ps1").toString(),"-Scenario",scenario,"-RunId",id,"-StateFile",stateFile.toString(),"-Confirmed")
   .directory(repository.toFile()).redirectOutput(runs.resolve(id+".log").toFile()).redirectError(runs.resolve(id+".err.log").toFile()).start();
  active.set(process);workers.submit(()->{try{process.waitFor();JsonNode current=read(id);String status=current.path("status").asString();if(status.equals("QUEUED")||status.equals("RUNNING"))Files.writeString(result,json.writeValueAsString(Map.of("id",id,"scenario",scenario,"status","FAILED","source","FRESH_LIVE","error","Runner ended before publishing completed cleanup. Inspect local operator logs.")));}catch(InterruptedException e){Thread.currentThread().interrupt();}catch(IOException ignored){/* Disk/read error remains visible on the next request. */}finally{active.compareAndSet(process,null);}});
  return Map.of("id",id,"scenario",scenario);
 }
 public JsonNode read(String id) throws IOException {Path path=runPath(id);try{return readJson(path);}catch(NoSuchFileException e){throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Execution not found");}}
 public List<JsonNode> history() throws IOException {try(var files=Files.list(runs)){return files.filter(p->p.getFileName().toString().matches("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\.json")).map(p->{try{return readJson(p);}catch(IOException e){return json.createObjectNode();}}).sorted(Comparator.comparing((JsonNode n)->n.path("started").asString("")).reversed()).limit(50).toList();}}
 public void cancel(String id) throws IOException {JsonNode run=read(id);if(Set.of("RUNNING","QUEUED").contains(run.path("status").asString()))Files.writeString(runs.resolve(id+".cancel"),"cancel requested");}
 public List<Map<String,Object>> evidence() throws IOException {
  List<Map<String,Object>> values=new ArrayList<>();
  for(String[] item:List.of(new String[]{"Recovery acceptance","docs/evidence/application-recovery-20261209.json","2026-12-09"},new String[]{"SonarQube and coverage","docs/evidence/quality-20261210.json","2026-12-10"},new String[]{"Gateway security","docs/evidence/gateway-security-20261209.json","2026-12-09"})){
   Path path=repository.resolve(item[1]);if(Files.isRegularFile(path))values.add(Map.of("title",item[0],"source","PREVIOUSLY_RECORDED","recordedDate",item[2],"file",item[1],"available",true));
  }return values;
 }
 @PreDestroy void close(){workers.shutdown();/* Never kill a runner mid-cleanup. Official Stop coordinates cancellation first. */}
}
