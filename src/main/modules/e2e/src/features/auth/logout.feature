@sessions
Feature: End an independently created session
  Background:
    Given the ABCDesktop platform is up
    When I sign in with my reserved CSV account
    And my desktop is up

  Scenario: Deleting the session releases the desktop
    When I delete my session
    Then my desktop is gone from the cluster

  Scenario: Disconnecting and reconnecting preserves the original desktop
    When I disconnect, keeping my desktop
    Then my desktop is still reachable
    And my original desktop pod is present in the cluster
    When I sign in again with my reserved CSV account
    Then my desktop is still reachable
    And my original desktop pod is present in the cluster
    When I delete my session
    Then my desktop is gone from the cluster
