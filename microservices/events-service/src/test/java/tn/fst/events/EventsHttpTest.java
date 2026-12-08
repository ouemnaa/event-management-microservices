package tn.fst.events;
import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.time.LocalDate;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import tn.fst.events.services.ResilientCalls;
import tn.fst.events.persistence.*;
import static org.assertj.core.api.Assertions.assertThat;
@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false",
 "spring.datasource.url=jdbc:h2:mem:events;DB_CLOSE_DELAY=-1","spring.jpa.hibernate.ddl-auto=create-drop",
 "participants.resilience.permits=100","spring.cloud.openfeign.client.config.default.read-timeout=100"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class EventsHttpTest {
 static HttpServer provider;
 static AtomicInteger attempts=new AtomicInteger();static volatile int status=200;static volatile boolean active=true;static volatile long delay;
 static {
  try{
   provider=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
   provider.setExecutor(Executors.newCachedThreadPool(r->{var t=new Thread(r);t.setDaemon(true);return t;}));
   provider.createContext("/api/v1/participants/7",e->{attempts.incrementAndGet();int response=status;boolean enabled=active;long wait=delay;
    try{Thread.sleep(wait);}catch(InterruptedException ex){Thread.currentThread().interrupt();}
    try{byte[] data=("{\"idPart\":7,\"nom\":\"Test\",\"prenom\":\"Emna\",\"tache\":\"INVITE\",\"active\":"+enabled+"}").getBytes();e.getResponseHeaders().add("Content-Type","application/json");if(response==429)e.getResponseHeaders().add("Retry-After","1");e.sendResponseHeaders(response,data.length);e.getResponseBody().write(data);}finally{e.close();}
   });
   provider.createContext("/api/v1/participants/batch",e->{attempts.incrementAndGet();
    byte[] data=("[{\"idPart\":7,\"nom\":\"Test\",\"prenom\":\"Emna\",\"tache\":\"INVITE\",\"active\":"+active+"}]").getBytes();
    e.getResponseHeaders().add("Content-Type","application/json");e.sendResponseHeaders(status,data.length);e.getResponseBody().write(data);e.close();
   });
   provider.createContext("/logistics",e->{
    boolean batch=e.getRequestURI().getPath().endsWith("batch");
    String value=new tools.jackson.databind.ObjectMapper().writeValueAsString(java.util.Map.of("idLog",8,"description","Chairs","reserve",true,"prixUnit",2.5,"quantite",4,"archived",false));
    byte[] data=(batch?"["+value+"]":value).getBytes();int code=e.getRequestURI().getPath().contains("999")?404:200;
    e.getResponseHeaders().add("Content-Type","application/json");e.sendResponseHeaders(code,data.length);e.getResponseBody().write(data);e.close();
   });provider.start();
  }catch(Exception e){throw new ExceptionInInitializerError(e);}
 }
 @DynamicPropertySource static void config(DynamicPropertyRegistry r){r.add("spring.cloud.openfeign.client.config.participant-service.url",()->"http://127.0.0.1:"+provider.getAddress().getPort());r.add("spring.cloud.openfeign.client.config.logistics-service.url",()->"http://127.0.0.1:"+provider.getAddress().getPort());}
 @AfterAll static void stop(){provider.stop(0);}
 @LocalServerPort int port;
 @Autowired ResilientCalls policy;
 @Autowired EventRepository events;
 @Autowired RegistrationRepository registrations;
 @Autowired LogisticsLinkRepository links;
 @BeforeEach void reset(){links.deleteAll();registrations.deleteAll();events.deleteAll();status=200;active=true;delay=0;attempts.set(0);policy.breaker().reset();}
 HttpResponse<String> call(String method,String path,String body)throws Exception{return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/api/v1/events"+path)).header("Content-Type","application/json").method(method,HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());}
 String event(String description,String start,String end){return "{\"description\":\""+description+"\",\"dateDebut\":\""+start+"\",\"dateFin\":\""+end+"\",\"cout\":25.50}";}
 int create()throws Exception{var r=call("POST","",event("Conference","2027-01-01","2027-01-02"));assertThat(r.statusCode()).isEqualTo(201);return new tools.jackson.databind.ObjectMapper().readTree(r.body()).get("idEvent").asInt();}
 @Test void databaseUniquenessRejectsBypassedServiceDuplicate()throws Exception{
  int id=create();registrations.saveAndFlush(new tn.fst.events.domain.Registration(id,7));
  org.assertj.core.api.Assertions.assertThatThrownBy(()->registrations.saveAndFlush(new tn.fst.events.domain.Registration(id,7)))
   .isInstanceOf(org.springframework.dao.DataIntegrityViolationException.class);
  assertThat(registrations.countByEventId(id)).isEqualTo(1);
 }
 @Test void participantPageValidationAndEmptyListDoNotCallDependency()throws Exception{
  int id=create();
  assertThat(call("GET","/"+id+"/participants?page=-1","").statusCode()).isEqualTo(400);
  assertThat(call("GET","/"+id+"/participants?size=101","").statusCode()).isEqualTo(400);
  assertThat(call("GET","/"+id+"/participants","").body()).isEqualTo("[]");assertThat(attempts).hasValue(0);
 }
 @Test void logisticsAssociationCardinalityAndReservedCost()throws Exception{
  int id=create();int other=create();
  assertThat(call("POST","/"+id+"/logistics/8","").statusCode()).isEqualTo(201);
  assertThat(call("GET","/"+id+"/logistics/cost","").body()).contains("10.0");
  assertThat(call("GET","/"+id+"/logistics/reserved","").body()).contains("Chairs");
  assertThat(call("GET","/logistics/reserved?startFrom=2027-01-01&startTo=2027-01-02","").body()).contains("Chairs");
  assertThat(call("POST","/"+id+"/logistics/8","").statusCode()).isEqualTo(409);
  assertThat(call("POST","/"+other+"/logistics/8","").statusCode()).isEqualTo(409);
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(409);
  assertThat(call("POST","/"+id+"/logistics/999","").statusCode()).isEqualTo(404);
  assertThat(call("DELETE","/"+id+"/logistics/8","").statusCode()).isEqualTo(204);
  assertThat(call("POST","/"+other+"/logistics/8","").statusCode()).isEqualTo(201);
 }
 @Test void metadataCrudFilteringAndValidation()throws Exception{
  int id=create();assertThat(call("GET","/"+id,"").body()).contains("Conference","25.50");
  assertThat(call("GET","?startFrom=2027-01-01&startTo=2027-01-01","").body()).contains("Conference");
  assertThat(call("GET","?startFrom=2028-01-01&startTo=2028-01-02","").body()).isEqualTo("[]");
  assertThat(call("GET","?startFrom=2027-01-01","").statusCode()).isEqualTo(400);
  assertThat(call("GET","?startFrom=2027-02-01&startTo=2027-01-01","").statusCode()).isEqualTo(400);
  assertThat(call("POST","",event("Bad","2027-01-02","2027-01-01")).statusCode()).isEqualTo(400);
  assertThat(call("POST","","{}").statusCode()).isEqualTo(400);
  String today=LocalDate.now(java.time.ZoneId.of("Africa/Tunis")).toString();
  assertThat(call("PUT","/"+id,event("Updated",today,today)).statusCode()).isEqualTo(200);
  assertThat(call("GET","/upcoming","").body()).contains("Updated");
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(204);
  assertThat(call("GET","/"+id,"").statusCode()).isEqualTo(404);
 }
 @Test void registrationsPersistPreventDuplicatesAndProtectDeletion()throws Exception{
  int id=create();assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(201);
  assertThat(call("GET","/"+id+"/participants","").body()).contains("Emna");
  assertThat(call("GET","/"+id+"/participants/count","").body()).contains("\"count\":1");
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(409);
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(409);
  active=false;
  assertThat(call("GET","/"+id+"/participants","").body()).contains("\"active\":false");
  assertThat(call("DELETE","/"+id+"/participants/7","").statusCode()).isEqualTo(204);
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(409);
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(204);
 }
 @Test void missingEventDoesNotCallParticipantAnd404IsNotRetried()throws Exception{
  assertThat(call("POST","/2147483647/participants/7","").statusCode()).isEqualTo(404);assertThat(attempts).hasValue(0);
  int id=create();status=404;assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(404);
  assertThat(attempts).hasValue(1);assertThat(registrations.count()).isZero();
 }
 @Test void unavailableParticipantRetriesButNeverPersistsRegistration()throws Exception{
  int id=create();status=503;long start=System.nanoTime();
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(503);
  assertThat(attempts).hasValue(3);assertThat((System.nanoTime()-start)/1_000_000).isGreaterThanOrEqualTo(1000);
  assertThat(registrations.count()).isZero();status=200;
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(201);
 }
 @Test void downstreamRateRejectionWithRetryAfterIsNotRetried()throws Exception{
  int id=create();status=429;
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(429);
  assertThat(attempts).hasValue(1);assertThat(registrations.count()).isZero();
 }
 @Test void timeoutNeverAcceptsRegistration()throws Exception{
  int id=create();delay=300;
  assertThat(call("POST","/"+id+"/participants/7","").statusCode()).isEqualTo(504);
  assertThat(registrations.count()).isZero();assertThat(attempts).hasValue(3);
 }
 @Test void concurrentDuplicatesCommitExactlyOneRegistration()throws Exception{
  int id=create();var pool=Executors.newFixedThreadPool(2);var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
  try{Callable<Integer> operation=()->{ready.countDown();go.await();return call("POST","/"+id+"/participants/7","").statusCode();};
   var a=pool.submit(operation);var b=pool.submit(operation);ready.await();go.countDown();
   assertThat(java.util.List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
   assertThat(registrations.countByEventId(id)).isEqualTo(1);
  }finally{pool.shutdownNow();}
 }
}
