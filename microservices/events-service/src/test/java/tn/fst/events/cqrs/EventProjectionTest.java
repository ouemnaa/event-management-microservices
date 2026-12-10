package tn.fst.events.cqrs;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.transaction.PlatformTransactionManager;
import org.axonframework.eventhandling.GenericDomainEventMessage;
import org.axonframework.config.DefaultConfigurer;
import org.axonframework.eventsourcing.eventstore.inmemory.InMemoryEventStorageEngine;
import org.axonframework.messaging.responsetypes.ResponseTypes;
import tn.fst.events.api.*;
import tn.fst.events.persistence.*;
import tn.fst.events.services.*;
import static tn.fst.events.cqrs.EventMessages.*;
import static org.assertj.core.api.Assertions.*;

@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false","spring.datasource.url=jdbc:h2:mem:projection;DB_CLOSE_DELAY=-1","spring.jpa.hibernate.ddl-auto=create-drop"})
class EventProjectionTest {
 @Autowired EventRepository events;@Autowired EventIdentityRepository identities;@Autowired EventIdAllocator ids;
 @Autowired EventService legacy;@Autowired RegistrationStore registrations;@Autowired PlatformTransactionManager transactions;
 @Autowired RegistrationRepository registrationRows;@Autowired LogisticsLinkRepository links;
 private EventProjector projector;private TransactionTemplate tx;
 final LocalDate start=LocalDate.of(2020,1,1),end=start.plusDays(1);final BigDecimal cost=new BigDecimal("10.00");
 @BeforeEach void setup(){links.deleteAll();registrationRows.deleteAll();events.deleteAll();identities.deleteAll();projector=new EventProjector(events,identities);tx=new TransactionTemplate(transactions);}
 EventCreatedEvent create(){int id=ids.next();var created=new EventCreatedEvent(UUID.randomUUID().toString(),id,"Conference",start,end,cost);project(created,0);return created;}
 void project(EventCreatedEvent event,long sequence){tx.executeWithoutResult(s->projector.on(event,new GenericDomainEventMessage<>("EventAggregate",event.aggregateId(),sequence,event)));}
 void project(EventUpdatedEvent event,long sequence){tx.executeWithoutResult(s->projector.on(event,new GenericDomainEventMessage<>("EventAggregate",event.aggregateId(),sequence,event)));}
 @Test void duplicatesAreIdempotentAndOlderCreateCannotOverwriteUpdate(){var e=create();project(e,0);var update=new EventUpdatedEvent(e.aggregateId(),e.eventId(),"Updated",start,end,cost);project(update,1);project(update,1);project(e,0);assertThat(events.count()).isEqualTo(1);assertThat(events.findById(e.eventId()).orElseThrow().description).isEqualTo("Updated");assertThat(identities.findById(e.eventId()).orElseThrow().aggregateId).isEqualTo(e.aggregateId());}
 @Test void actualQueryHandlersReadPersistentProjection(){var e=create();var config=DefaultConfigurer.defaultConfiguration(false).configureEmbeddedEventStore(c->new InMemoryEventStorageEngine()).registerQueryHandler(c->projector).buildConfiguration();config.start();try{assertThat(config.queryGateway().query(new FindEventQuery(e.eventId()),ResponseTypes.instanceOf(EventResponse.class)).join().idEvent()).isEqualTo(e.eventId());assertThat(config.queryGateway().query(new ListEventsQuery(),ResponseTypes.multipleInstancesOf(EventResponse.class)).join()).hasSize(1);}finally{config.shutdown();}}
 @Test void legacyAndCqrsIdsDoNotCollideAndDirectWritesAreBlocked(){var old=legacy.create(new EventWriteRequest("Legacy",start,end,cost));var e=create();assertThat(e.eventId()).isGreaterThan(old.idEvent());assertThat(legacy.get(e.eventId()).idEvent()).isEqualTo(e.eventId());assertThatThrownBy(()->legacy.update(e.eventId(),new EventWriteRequest("Bypass",start,end,cost))).isInstanceOf(org.springframework.web.server.ResponseStatusException.class).hasMessageContaining("409");assertThatThrownBy(()->registrations.deleteEvent(e.eventId())).hasMessageContaining("409");assertThat(legacy.update(old.idEvent(),new EventWriteRequest("Still legacy",start,end,cost)).description()).isEqualTo("Still legacy");}
 @Test void projectionRefusesToOverwriteLegacyRecord(){var old=legacy.create(new EventWriteRequest("Legacy",start,end,cost));var bad=new EventCreatedEvent("other",old.idEvent(),"Overwrite",start,end,cost);assertThatThrownBy(()->project(bad,0)).isInstanceOf(IllegalStateException.class);assertThat(legacy.get(old.idEvent()).description()).isEqualTo("Legacy");}
 @Test void outOfOrderUpdateRollsBack(){var e=create();assertThatThrownBy(()->project(new EventUpdatedEvent(e.aggregateId(),e.eventId(),"Gap",start,end,cost),2)).isInstanceOf(IllegalStateException.class);assertThat(legacy.get(e.eventId()).description()).isEqualTo("Conference");}
 @Test void projectedEventRetainsRegistrationAndEligibilityData(){var e=create();registrations.add(e.eventId(),7);assertThat(registrations.count(e.eventId())).isEqualTo(1);var views=new EventViews(events,registrationRows,links);assertThat(views.eligibility(e.eventId(),7).registered()).isTrue();assertThat(views.snapshots().get(0).participantIds()).containsExactly(7);}
 @Test void allocatorAdvancesBeyondPreexistingNumericReferences(){var imported=new tn.fst.events.domain.Event("Preexisting",start,end,cost);imported.idEvent=1_000_000;events.saveAndFlush(imported);int next=ids.next();assertThat(next).isGreaterThan(imported.idEvent);assertThat(legacy.get(imported.idEvent).description()).isEqualTo("Preexisting");}
 @Test void projectionTelemetryCountsAppliedAndDuplicateWithoutIdentityTags(){var meters=new io.micrometer.core.instrument.simple.SimpleMeterRegistry();projector.metrics(meters);var e=create();project(e,0);assertThat(meters.get("events.projection.handled").tags("kind","created","outcome","applied").counter().count()).isEqualTo(1);assertThat(meters.get("events.projection.handled").tags("kind","created","outcome","duplicate").counter().count()).isEqualTo(1);assertThat(meters.getMeters()).isNotEmpty().allSatisfy(m->assertThat(m.getId().getTags()).isNotEmpty().allSatisfy(tag->assertThat(tag.getKey()).isIn("kind","outcome")));}
}
