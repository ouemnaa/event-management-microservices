package tn.fst.events.cqrs;

import javax.sql.DataSource;
import org.axonframework.axonserver.connector.*;
import org.axonframework.axonserver.connector.event.axon.AxonServerEventStore;
import org.axonframework.config.DefaultConfigurer;
import org.axonframework.config.Configuration;
import org.axonframework.eventhandling.TrackingEventProcessorConfiguration;
import org.axonframework.eventhandling.PropagatingErrorHandler;
import org.axonframework.eventhandling.tokenstore.jdbc.JdbcTokenStore;
import org.axonframework.serialization.jackson3.Jackson3Serializer;
import org.axonframework.spring.jdbc.SpringDataSourceConnectionProvider;
import org.axonframework.spring.messaging.unitofwork.SpringTransactionManager;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.PlatformTransactionManager;

/** Explicit configuration avoids loading Axon infrastructure in the unchanged CRUD profile. */
@org.springframework.context.annotation.Configuration @Profile("cqrs")
public class AxonConfiguration {
 @Bean public AxonServerConfiguration axonServerSettings(
   @Value("${axon.axonserver.servers:localhost:8124}") String servers,
   @Value("${axon.axonserver.context:default}") String context,
   @Value("${axon.axonserver.token:}") String token){
  var s=new AxonServerConfiguration();s.setServers(servers);s.setContext(context);s.setToken(token);
  s.setComponentName("events-service");s.setClientId("events-service-"+java.util.UUID.randomUUID());
  s.setConnectTimeout(2000);s.setCommitTimeout(5000);s.setReconnectInterval(1000);return s;
 }
 @Bean(initMethod="start",destroyMethod="shutdown") public AxonServerConnectionManager axonConnections(AxonServerConfiguration settings){return AxonServerConnectionManager.builder().axonServerConfiguration(settings).build();}
 @Bean(initMethod="start",destroyMethod="shutdown") public Configuration eventAxonConfiguration(
   AxonServerConfiguration settings,AxonServerConnectionManager connections,DataSource dataSource,
   PlatformTransactionManager springTransactions,EventProjector projector){
  var serializer=Jackson3Serializer.builder().build();
  var transactions=new SpringTransactionManager(springTransactions);
  // Checkpoints and projection writes share the same Spring/JPA transaction and datasource.
  new JdbcTemplate(dataSource).execute("CREATE TABLE IF NOT EXISTS TokenEntry (processorName VARCHAR(255) NOT NULL, segment INTEGER NOT NULL, token BLOB, tokenType VARCHAR(255), timestamp VARCHAR(255), owner VARCHAR(255), PRIMARY KEY(processorName,segment))");
  var tokens=JdbcTokenStore.builder().connectionProvider(new SpringDataSourceConnectionProvider(dataSource)).serializer(serializer).build();
  var configurer=DefaultConfigurer.defaultConfiguration(false)
   .configureSerializer(c->serializer).configureEventSerializer(c->serializer).configureMessageSerializer(c->serializer)
   .configureTransactionManager(c->transactions)
   .configureEventStore(c->AxonServerEventStore.builder().configuration(settings).platformConnectionManager(connections).eventSerializer(serializer).snapshotSerializer(serializer).snapshotFilter(c.snapshotFilter()).upcasterChain(c.upcasterChain()).build())
   .configureAggregate(EventAggregate.class)
   .registerEventHandler(c->projector).registerQueryHandler(c->projector);
  configurer.eventProcessing()
   .registerTokenStore(c->tokens)
   .registerListenerInvocationErrorHandler("event-read-model",c->PropagatingErrorHandler.instance())
   .registerTrackingEventProcessor("event-read-model",Configuration::eventStore,c->TrackingEventProcessorConfiguration.forSingleThreadedProcessing().andInitialTrackingToken(source->source.createTailToken()).andTokenClaimInterval(1000,java.util.concurrent.TimeUnit.MILLISECONDS));
  return configurer.buildConfiguration();
 }
}
