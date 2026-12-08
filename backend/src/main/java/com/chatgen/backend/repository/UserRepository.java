package com.chatgen.backend.repository;

import com.chatgen.backend.model.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface UserRepository extends JpaRepository<User, UUID> {
    Optional<User> findByUsername(String username);
    Optional<User> findByEmail(String email);

    @Query("""
        SELECT u FROM User u
        WHERE u.id <> :excludeId
          AND (LOWER(u.username) LIKE LOWER(CONCAT('%', :q, '%'))
               OR LOWER(u.displayName) LIKE LOWER(CONCAT('%', :q, '%')))
        ORDER BY u.username ASC
    """)
    List<User> searchByUsernameOrDisplayName(@Param("q") String query, @Param("excludeId") UUID excludeId);
}
