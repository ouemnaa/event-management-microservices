package tn.fst.events.cqrs;

import org.axonframework.test.aggregate.AggregateTestFixture;
import org.junit.jupiter.api.Test;
import java.math.BigDecimal;
import java.time.LocalDate;
import static tn.fst.events.cqrs.EventMessages.*;

class EventAggregateTest {
 private final LocalDate start=LocalDate.of(2020,1,1),end=start.plusDays(1);
 private final BigDecimal cost=new BigDecimal("25.50");
 private AggregateTestFixture<EventAggregate> fixture(){return new AggregateTestFixture<>(EventAggregate.class);}
 @Test void createEmitsRealDomainEvent(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42," Conference ",start,end,cost)).expectSuccessfulHandlerExecution().expectEvents(new EventCreatedEvent("aggregate",42,"Conference",start,end,cost));}
 @Test void reconstructsIdentityAndStateBeforeUpdate(){fixture().given(new EventCreatedEvent("aggregate",42,"Before",start,end,cost),new EventUpdatedEvent("aggregate",42,"Middle",start,end,cost))
  .when(new UpdateEventCommand("aggregate","After",start,end,cost)).expectSuccessfulHandlerExecution().expectEvents(new EventUpdatedEvent("aggregate",42,"After",start,end,cost));}
 @Test void invalidDateRangeEmitsNothing(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Bad",end,start,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void negativeCostUpdateEmitsNothing(){fixture().given(new EventCreatedEvent("aggregate",42,"Before",start,end,cost)).when(new UpdateEventCommand("aggregate","After",start,end,new BigDecimal("-1"))).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void invalidIdentityAndDescriptionRejected(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",0," ",start,end,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
}
