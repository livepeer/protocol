// SPDX-License-Identifier: MIT
pragma solidity 0.8.9;

import "./GenericMock.sol";

contract L2MigratorMock is GenericMock {
    mapping(address => address) public delegatorPools;

    // The real L2Migrator writes to delegatorPools in finalizeMigrateDelegator() when it creates a pool
    // this function is just a helper to set the mapping for testing purposes
    function setDelegatorPool(address _l1Addr, address _pool) external {
        delegatorPools[_l1Addr] = _pool;
    }
}
