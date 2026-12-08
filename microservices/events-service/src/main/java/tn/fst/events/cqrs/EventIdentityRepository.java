package tn.fst.events.cqrs;
import org.springframework.data.jpa.repository.JpaRepository;
public interface EventIdentityRepository extends JpaRepository<EventIdentity,Integer>{}
