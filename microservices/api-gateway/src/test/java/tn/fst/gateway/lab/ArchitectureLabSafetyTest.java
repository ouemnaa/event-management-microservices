package tn.fst.gateway.lab;

import java.nio.file.*;
import java.util.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.*;

class ArchitectureLabSafetyTest {
 @TempDir Path directory;
 private ArchitectureLabService service(boolean enabled) throws Exception {
  Files.createDirectories(directory.resolve("target"));
  Files.writeString(directory.resolve("target/state.json"),"{\"status\":\"running\",\"settings\":{\"ArchitectureLab\":"+enabled+"}}");
  return new ArchitectureLabService(directory.toString(),"target/state.json","127.0.0.1");
 }
 @Test void rejectsNonLoopbackBinding(){assertThatThrownBy(()->new ArchitectureLabService(directory.toString(),"state.json","0.0.0.0")).isInstanceOf(IllegalStateException.class);}
 @Test void shellTextIsNotAScenario() throws Exception {var lab=service(true);try{assertThatThrownBy(()->lab.start("powershell.exe; Remove-Item",true)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("400");assertThat(lab.history()).isEmpty();}finally{lab.close();}}
 @Test void arbitraryFilePathsCannotBeReadOrCancelled() throws Exception {var lab=service(true);try{assertThatThrownBy(()->lab.read("../../credentials.clixml")).isInstanceOf(ResponseStatusException.class).hasMessageContaining("400");assertThatThrownBy(()->lab.cancel("../state.json")).isInstanceOf(ResponseStatusException.class);}finally{lab.close();}}
 @Test void disruptiveScenarioRequiresExplicitConfirmationBeforeProcessLaunch() throws Exception {var lab=service(true);try{assertThatThrownBy(()->lab.start("database",false)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("409");assertThat(lab.history()).isEmpty();}finally{lab.close();}}
 @Test void evenConfirmedScenarioRequiresLauncherMode() throws Exception {var lab=service(false);try{assertThatThrownBy(()->lab.start("recovery",true)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("403");assertThat(lab.history()).isEmpty();}finally{lab.close();}}
 @Test void everyFaultAndWriteScenarioRequiresConfirmation(){
  var guarded=Set.of("retry","rate-limit","circuit","unavailable","latency","incorrect","database","recovery","cqrs","five-failures");
  assertThat(ArchitectureLabService.SCENARIOS.stream().filter(ArchitectureLabService.Scenario::disruptive).map(ArchitectureLabService.Scenario::id).toList()).containsExactlyInAnyOrderElementsOf(guarded);
 }
 @Test void cancellationOnlySignalsItsOwnExistingRun() throws Exception {
  var lab=service(true);String id=UUID.randomUUID().toString();Path runs=directory.resolve(".application/lab/runs");
  Files.writeString(runs.resolve(id+".json"),"{\"id\":\""+id+"\",\"status\":\"RUNNING\"}");
  try{lab.cancel(id);assertThat(Files.readString(runs.resolve(id+".cancel"))).contains("cancel requested");assertThat(lab.read(id).path("status").asString()).isEqualTo("RUNNING");}finally{lab.close();}
 }
 @Test void windowsUtf8BomReportsAreReadWithoutChangingTheirData() throws Exception {
  var lab=service(true);String id=UUID.randomUUID().toString();Path file=directory.resolve(".application/lab/runs/"+id+".json");
  Files.writeString(file,"\ufeff{\"id\":\""+id+"\",\"status\":\"PASSED\"}");
  try{assertThat(lab.read(id).path("status").asString()).isEqualTo("PASSED");assertThat(lab.history()).hasSize(1);}finally{lab.close();}
 }
 @Test void historyIsChronologicalAndContainsOnlyPublishedReports() throws Exception {
  var lab=service(true);Path runs=directory.resolve(".application/lab/runs");String older=UUID.randomUUID().toString(),newer=UUID.randomUUID().toString();
  Files.writeString(runs.resolve(older+".json"),"{\"id\":\""+older+"\",\"started\":\"2026-01-01T00:00:00Z\",\"status\":\"PASSED\"}");Files.writeString(runs.resolve(newer+".json"),"{\"id\":\""+newer+"\",\"started\":\"2026-01-02T00:00:00Z\",\"status\":\"FAILED\"}");Files.writeString(runs.resolve("operator.err.log"),"private operator-only details");
  Files.writeString(runs.resolve("operator-private.json"),"{\"private\":\"not an execution report\"}");
  try{assertThat(lab.history().stream().map(x->x.path("id").asString()).toList()).containsExactly(newer,older);}finally{lab.close();}
 }
 @Test void localNodeHealthUsesHttp11WithoutAnH2cUpgrade() throws Exception {
  var server=com.sun.net.httpserver.HttpServer.create(new java.net.InetSocketAddress("127.0.0.1",0),0);
  var upgrade=new java.util.concurrent.atomic.AtomicReference<String>();
  server.createContext("/",exchange->{upgrade.set(exchange.getRequestHeaders().getFirst("Upgrade"));byte[] html="<app-root></app-root>".getBytes(java.nio.charset.StandardCharsets.UTF_8);exchange.sendResponseHeaders(200,html.length);try(var output=exchange.getResponseBody()){output.write(html);}});
  var lab=service(true);server.start();
  try{assertThat(lab.get("http://127.0.0.1:"+server.getAddress().getPort()+"/")).contains("<app-root");assertThat(upgrade.get()).isNull();}finally{server.stop(0);lab.close();}
 }

}
