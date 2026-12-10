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
 @org.junit.jupiter.params.ParameterizedTest
 @org.junit.jupiter.params.provider.NullAndEmptySource
 @org.junit.jupiter.params.provider.ValueSource(strings={" ","\t"})
 void missingAggregateIdentityNeverEmitsAnEvent(String identity){fixture().givenNoPriorActivity().when(new CreateEventCommand(identity,42,"Valid",start,end,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @org.junit.jupiter.params.ParameterizedTest
 @org.junit.jupiter.params.provider.NullAndEmptySource
 @org.junit.jupiter.params.provider.ValueSource(strings={" ","\t"})
 void invalidDescriptionCannotUpdateExistingHistory(String description){fixture().given(new EventCreatedEvent("aggregate",42,"Before",start,end,cost)).when(new UpdateEventCommand("aggregate",description,start,end,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void excessiveDescriptionNeverEmitsEvent(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"x".repeat(256),start,end,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void missingStartRejectedBeforeEventEmission(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",null,end,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void missingEndRejectedBeforeEventEmission(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",start,null,cost)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void missingCostRejectedBeforeEventEmission(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",start,end,null)).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void fractionalMillimesBeyondBackendScaleRejected(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",start,end,new BigDecimal("1.001"))).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void overflowingMoneyPrecisionRejected(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",start,end,new BigDecimal("1000000000000.00"))).expectException(IllegalArgumentException.class).expectNoEvents();}
 @Test void zeroCostAndSameDayEventAreSupported(){fixture().givenNoPriorActivity().when(new CreateEventCommand("aggregate",42,"Valid",start,start,BigDecimal.ZERO)).expectSuccessfulHandlerExecution().expectEvents(new EventCreatedEvent("aggregate",42,"Valid",start,start,BigDecimal.ZERO));}
}
